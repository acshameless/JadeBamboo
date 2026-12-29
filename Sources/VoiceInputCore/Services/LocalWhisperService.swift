import AVFoundation
import Darwin
import Foundation

public enum LocalWhisperError: LocalizedError, Equatable {
    case microphoneNotAuthorized
    case runtimeNotInstalled
    case modelNotDownloaded(String)
    case transcriptionFailed(String)
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .microphoneNotAuthorized:
            return L10n.t("err_mic_not_auth")
        case .runtimeNotInstalled:
            return L10n.t("err_whisper_runtime_missing")
        case .modelNotDownloaded(let name):
            return String(format: L10n.t("err_whisper_model_missing_fmt"), name)
        case .transcriptionFailed(let msg):
            return String(format: L10n.t("err_whisper_failed_fmt"), msg)
        case .emptyResponse:
            return L10n.t("err_no_speech")
        }
    }
}

/// On-device offline multilingual ASR powered by `whisper.cpp` (Apple Silicon Metal accelerated).
/// Keeps a resident `whisper-server` bound strictly to `127.0.0.1` so the GGML model stays warm in
/// GPU memory (~0.2s latency per dictation), with automatic fallback to `whisper-cli`.
public final class LocalWhisperService: SpeechRecognizing, @unchecked Sendable {
    public var onPartialResult: ((UInt64, String) -> Void)?
    public var onAudioLevel: ((UInt64, Double) -> Void)?
    public var onError: ((UInt64, Error) -> Void)?

    private let settings: AppSettings
    private let modelManager: LocalASRModelManager
    private let recorder: FastPCMAudioRecorder
    private let session: URLSession
    private let stateQueue = DispatchQueue(label: "com.voiceinput.localwhisper.state")
    private let serverQueue = DispatchQueue(label: "com.voiceinput.localwhisper.server", qos: .utility)

    private var currentSessionID: UInt64 = 0
    private var sessionLanguages: [UInt64: RecognitionLanguage] = [:]
    private var livePreviewTasks: [UInt64: Task<Void, Never>] = [:]
    private var receivedProvisionalSessions: Set<UInt64> = []
    private var serverProcess: Process?
    private var serverModelPath: String?
    private var serverPort: Int = 18181
    private var idleUnloadWorkItem: DispatchWorkItem?
    private static let idleUnloadSeconds: TimeInterval = 300 // Auto-sleep after 5 min idle to free ~700MB RAM

    public init(
        settings: AppSettings = .shared,
        modelManager: LocalASRModelManager = .shared,
        recorder: FastPCMAudioRecorder = FastPCMAudioRecorder(),
        session: URLSession? = nil
    ) {
        self.settings = settings
        self.modelManager = modelManager
        self.recorder = recorder
        if let session = session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.waitsForConnectivity = false
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 45
            self.session = URLSession(configuration: config)
        }
    }

    deinit {
        shutdownServer()
    }

    public func prewarm() {
        recorder.prewarm()
        guard settings.asrEngine == .localWhisper,
              let modelURL = modelManager.installedModelURL(id: settings.localWhisperModelID) else {
            return
        }
        ensureServerRunning(modelPath: modelURL.path)
    }

    public func shutdownServer() {
        serverQueue.sync {
            terminateServerLocked()
        }
    }

    public func startRecording(language: RecognitionLanguage) throws -> UInt64 {
        let micGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        guard micGranted else { throw LocalWhisperError.microphoneNotAuthorized }

        guard LocalASRModelManager.isRuntimeAvailable else {
            throw LocalWhisperError.runtimeNotInstalled
        }

        let model = LocalWhisperModel.find(id: settings.localWhisperModelID)
        guard let modelURL = modelManager.installedModelURL(id: model.id) else {
            throw LocalWhisperError.modelNotDownloaded(model.displayName)
        }

        // Ensure warm resident server is booting/running in background
        ensureServerRunning(modelPath: modelURL.path)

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
                guard let self = self else { return }
                self.stateQueue.sync { _ = self.receivedProvisionalSessions.insert(sessionID) }
                self.onPartialResult?(sessionID, text)
            },
            onAudioLevel: { [weak self] level in
                self?.onAudioLevel?(sessionID, level)
            },
            onError: { [weak self] error in
                self?.onError?(sessionID, error)
            }
        )

        // Fallback live preview via warm resident whisper-server when Apple Speech provisional
        // preview is unavailable or hasn't emitted yet — guarantees real-time text in the HUD capsule.
        if settings.provisionalPreviewEnabled {
            let langCode = language.whisperLanguageCode ?? "auto"
            let previewTask = Task.detached(priority: .utility) { [weak self] in
                try? await Task.sleep(nanoseconds: 1_050_000_000)
                var lastSampleCount = 0
                while !Task.isCancelled {
                    guard let self = self else { return }
                    let (stillActive, hasApplePreview): (Bool, Bool) = self.stateQueue.sync {
                        (self.sessionLanguages[sessionID] != nil, self.receivedProvisionalSessions.contains(sessionID))
                    }
                    guard stillActive, !hasApplePreview else { return }

                    let snap = self.recorder.snapshotSamples(sessionID: sessionID, maxSeconds: 10.0)
                    if snap.count >= Int(FastPCMAudioRecorder.targetSampleRate * 0.45),
                       snap.count - lastSampleCount >= Int(FastPCMAudioRecorder.targetSampleRate * 0.35) {
                        lastSampleCount = snap.count
                        let trimmed = FastPCMAudioRecorder.trimSilence(samples: snap)
                        if trimmed.count >= Int(FastPCMAudioRecorder.targetSampleRate * 0.30) {
                            let wav = FastPCMAudioRecorder.encodeWAV(samples: trimmed, sampleRate: Int(FastPCMAudioRecorder.targetSampleRate))
                            if let text = try? await self.transcribeViaResidentServer(wavData: wav, languageCode: langCode, isNearSilent: false) {
                                let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                                let activeNow = self.stateQueue.sync { self.sessionLanguages[sessionID] != nil && !self.receivedProvisionalSessions.contains(sessionID) }
                                if activeNow, !clean.isEmpty {
                                    DispatchQueue.main.async { [weak self] in
                                        self?.onPartialResult?(sessionID, clean)
                                    }
                                }
                            }
                        }
                    }
                    try? await Task.sleep(nanoseconds: 950_000_000)
                }
            }
            stateQueue.sync {
                livePreviewTasks[sessionID]?.cancel()
                livePreviewTasks[sessionID] = previewTask
            }
        }

        return sessionID
    }

    public func stopRecording(sessionID: UInt64) async -> SpeechRecognitionOutcome {
        stateQueue.sync {
            livePreviewTasks.removeValue(forKey: sessionID)?.cancel()
            receivedProvisionalSessions.remove(sessionID)
        }
        let rawSamples = await recorder.stop(sessionID: sessionID)
        let trimmedSamples = FastPCMAudioRecorder.trimSilence(samples: rawSamples)
        guard trimmedSamples.count >= Int(FastPCMAudioRecorder.targetSampleRate * 0.12) else {
            return SpeechRecognitionOutcome(text: "", isFinal: true, timedOut: false)
        }
        let samples = FastPCMAudioRecorder.enhanceSpeechForASR(samples: trimmedSamples)

        let model = LocalWhisperModel.find(id: settings.localWhisperModelID)
        guard let modelURL = modelManager.installedModelURL(id: model.id) else {
            DispatchQueue.main.async { [weak self] in
                self?.onError?(sessionID, LocalWhisperError.modelNotDownloaded(model.displayName))
            }
            return SpeechRecognitionOutcome(text: "", isFinal: false, timedOut: false)
        }

        let langCode = stateQueue.sync {
            sessionLanguages.removeValue(forKey: sessionID)?.whisperLanguageCode
        } ?? "auto"

        let voiceProfile = PersonalVoiceProfileStore.shared
        let enrolledPrint = voiceProfile.voiceprintFilterEnabled ? voiceProfile.enrolledVoiceprint : nil

        // Split at natural pauses (>=280ms) for independent per-clause language detection (Auto-Detect),
        // long-speech chunking (>25s), AND/OR on-device speaker voiceprint filtering.
        let durationSec = Double(samples.count) / FastPCMAudioRecorder.targetSampleRate
        let dynamicMaxClauses = max(5, Int(ceil(durationSec / 25.0)) + 2)
        var clauses: [[Int16]] = (langCode == "auto" || enrolledPrint != nil || durationSec > 28.0)
            ? FastPCMAudioRecorder.splitByPauses(samples: samples, maxClauses: dynamicMaxClauses)
            : [samples]

        if let refPrint = enrolledPrint, clauses.count > 1 {
            clauses = SpeakerVoiceprintFilter.filterClauses(clauses, referenceVoiceprint: refPrint)
        }

        do {
            // Transcribe clauses sequentially: whisper-server processes one inference at a time,
            // and sequential fallback prevents spawning up to 5 concurrent ~550 MB whisper-cli processes.
            var orderedParts: [String] = []
            var lastClauseError: Error?
            for clause in clauses {
                let wavData = FastPCMAudioRecorder.encodeWAV(
                    samples: clause,
                    sampleRate: Int(FastPCMAudioRecorder.targetSampleRate)
                )
                let nearSilent = Self.isClauseNearSilent(clause)
                let piece: String
                do {
                    piece = try await transcribeViaResidentServer(
                        wavData: wavData,
                        languageCode: langCode,
                        isNearSilent: nearSilent
                    )
                } catch LocalWhisperError.emptyResponse {
                    // Resident server succeeded and confirmed blank audio — do NOT fall back to whisper-cli
                    continue
                } catch {
                    do {
                        piece = try await transcribeViaCLI(
                            wavData: wavData,
                            model: model,
                            modelPath: modelURL.path,
                            languageCode: langCode,
                            isNearSilent: nearSilent
                        )
                    } catch LocalWhisperError.emptyResponse {
                        continue
                    } catch {
                        // Preserve already-transcribed clauses if a later clause fails
                        lastClauseError = error
                        if orderedParts.isEmpty {
                            throw error
                        }
                        AppLogger.asr.warning("Local Whisper later clause failed; preserving \(orderedParts.count) earlier clauses: \(error.localizedDescription, privacy: .public)")
                        break
                    }
                }
                let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    orderedParts.append(trimmed)
                }
            }

            if orderedParts.isEmpty, let err = lastClauseError {
                throw err
            }

            let combined = orderedParts.joined(separator: " ")
            if !combined.isEmpty && voiceProfile.voiceprintFilterEnabled {
                let enrollSamples = clauses.count == 1 ? clauses[0] : clauses.flatMap { $0 }
                DispatchQueue.global(qos: .utility).async {
                    PersonalVoiceProfileStore.shared.enrollVoiceprint(from: enrollSamples)
                }
            }
            return SpeechRecognitionOutcome(text: combined, isFinal: true, timedOut: false)
        } catch {
            AppLogger.recordError(code: "LOCAL_WHISPER_FAIL", summary: error.localizedDescription)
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
                livePreviewTasks.removeValue(forKey: expected)?.cancel()
                receivedProvisionalSessions.remove(expected)
                if currentSessionID != expected { return }
            } else {
                sessionLanguages.removeAll()
                for (_, t) in livePreviewTasks { t.cancel() }
                livePreviewTasks.removeAll()
                receivedProvisionalSessions.removeAll()
            }
            currentSessionID &+= 1
            if currentSessionID == 0 { currentSessionID = 1 }
        }
        recorder.cancel(sessionID: sessionID)
    }

    // MARK: - Resident whisper-server

    private static var pidFileURL: URL {
        AppLogger.appSupportDirectory().appendingPathComponent("whisper-server.pid", isDirectory: false)
    }

    /// Reaps an orphaned `whisper-server` left behind by a prior crashed session (verifying binary path first).
    public static func reapOrphanedServer() {
        let url = pidFileURL
        guard let raw = try? String(contentsOf: url, encoding: .utf8),
              let pid = Int32(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 1 else {
            return
        }
        var pathBuf = [CChar](repeating: 0, count: 4096)
        let len = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
        if len > 0 {
            let exePath = String(cString: pathBuf)
            if exePath.hasSuffix("whisper-server") {
                kill(pid, SIGTERM)
                AppLogger.asr.info("Reaped orphaned whisper-server pid=\(pid)")
            }
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func ensureServerRunning(modelPath: String) {
        guard let serverBin = LocalASRModelManager.findWhisperServerBinary() else { return }
        serverQueue.async { [weak self] in
            guard let self = self else { return }
            self.scheduleIdleUnloadLocked()
            if let proc = self.serverProcess, proc.isRunning, self.serverModelPath == modelPath {
                return
            }
            self.terminateServerLocked()
            Self.reapOrphanedServer()

            // Dedicated port range 18100...18199 (disjoint from LocalQwen3ASRService 18200...18299)
            let port = Int.random(in: 18100...18199)
            let proc = Process()
            proc.executableURL = serverBin
            // Cap CPU threads conservatively (2-4) so background transcription never spikes fans or starves apps
            // Note: intentionally omit `-nf` so Whisper can fall back on temperature to escape repetition loops.
            let threads = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount / 2))
            proc.arguments = [
                "-m", modelPath,
                "-l", "auto",
                "--host", "127.0.0.1",
                "--port", String(port),
                "-t", String(threads),
                "--flash-attn",
                "-bo", "1",
                "-bs", "1",
                "-nt",
                "-sns"
            ]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice

            do {
                try proc.run()
                self.serverProcess = proc
                self.serverModelPath = modelPath
                self.serverPort = port
                try? "\(proc.processIdentifier)\n".write(to: Self.pidFileURL, atomically: true, encoding: .utf8)
                AppLogger.asr.info("Started resident whisper-server on 127.0.0.1:\(port) (threads=\(threads))")
            } catch {
                AppLogger.asr.error("Failed to start whisper-server: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func scheduleIdleUnloadLocked() {
        idleUnloadWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            AppLogger.asr.info("Auto-sleeping whisper-server after 5 min idle to reclaim RAM.")
            self.terminateServerLocked()
        }
        idleUnloadWorkItem = item
        serverQueue.asyncAfter(deadline: .now() + Self.idleUnloadSeconds, execute: item)
    }

    private func terminateServerLocked() {
        idleUnloadWorkItem?.cancel()
        idleUnloadWorkItem = nil
        if let proc = serverProcess, proc.isRunning {
            proc.terminate()
        }
        serverProcess = nil
        serverModelPath = nil
        try? FileManager.default.removeItem(at: Self.pidFileURL)
    }

    private func transcribeViaResidentServer(
        wavData: Data,
        languageCode: String,
        isNearSilent: Bool = false
    ) async throws -> String {
        let port: Int? = serverQueue.sync {
            guard let proc = serverProcess, proc.isRunning else { return nil }
            scheduleIdleUnloadLocked()
            return serverPort
        }
        guard let port = port,
              let url = URL(string: "http://127.0.0.1:\(port)/inference") else {
            throw LocalWhisperError.runtimeNotInstalled
        }

        // Wait briefly for a freshly started whisper-server to finish loading its weights
        // so we don't spawn a redundant second 547 MB whisper-cli process during cold warmup.
        if let healthURL = URL(string: "http://127.0.0.1:\(port)/health") {
            for _ in 0..<8 {
                var probe = URLRequest(url: healthURL)
                probe.timeoutInterval = 0.25
                if let (_, resp) = try? await session.data(for: probe),
                   let http = resp as? HTTPURLResponse,
                   (200...299).contains(http.statusCode) {
                    break
                }
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
        }

        var form = MultipartFormData()
        form.addField(name: "response_format", value: "json")
        form.addField(name: "temperature", value: "0.0")
        form.addField(name: "temperature_inc", value: "0.2")
        form.addField(name: "translate", value: "false")
        form.addField(name: "language", value: languageCode)
        // Never pass an English-containing prompt during `auto` language detection.
        if languageCode == "zh" {
            let vocab = (settings.customVocabularyTerms + PersonalVoiceProfileStore.shared.topLearnedTerms(limit: 12))
                .joined(separator: "、")
            let prompt = vocab.isEmpty
                ? "以下是普通话语音输入，请输出简体中文并保留标点符号。"
                : "以下是普通话语音输入，常用词：\(vocab)。"
            form.addField(name: "prompt", value: prompt)
        }
        form.addFile(name: "file", filename: "audio.wav", mimeType: "audio/wav", fileData: wavData)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(form.boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finalize()

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw LocalWhisperError.transcriptionFailed(L10n.t("err_whisper_server_unavail"))
        }

        let decoded: LocalWhisperJSONResponse
        do {
            decoded = try JSONDecoder().decode(LocalWhisperJSONResponse.self, from: data)
        } catch {
            throw LocalWhisperError.transcriptionFailed(L10n.t("err_malformed_response"))
        }
        let cleaned = Self.cleanTranscript(decoded.text, isNearSilent: isNearSilent)
        guard !cleaned.isEmpty else {
            throw LocalWhisperError.emptyResponse
        }
        return cleaned
    }

    private func transcribeViaCLI(
        wavData: Data,
        model: LocalWhisperModel,
        modelPath: String,
        languageCode: String,
        isNearSilent: Bool = false
    ) async throws -> String {
        guard let cliBin = LocalASRModelManager.findWhisperCLIBinary() else {
            throw LocalWhisperError.runtimeNotInstalled
        }

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("voiceinput-\(UUID().uuidString).wav")
                defer { try? FileManager.default.removeItem(at: tempURL) }

                do {
                    try wavData.write(to: tempURL, options: .atomic)
                } catch {
                    continuation.resume(throwing: LocalWhisperError.transcriptionFailed(error.localizedDescription))
                    return
                }

                let proc = Process()
                proc.executableURL = cliBin
                let threads = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount / 2))
                // Omit `-nf` so Whisper can use temperature fallback when entropy/compression flags a loop.
                var args = [
                    "-m", modelPath,
                    "-f", tempURL.path,
                    "-l", languageCode,
                    "-t", String(threads),
                    "--flash-attn",
                    "-bo", "1",
                    "-bs", "1",
                    "-sns",
                    "--no-timestamps",
                    "-nt",
                    "-np"
                ]
                if languageCode == "zh" {
                    args.append(contentsOf: ["--prompt", "以下是普通话语音输入，请输出简体中文并保留标点符号。"])
                }
                proc.arguments = args
                let stdout = Pipe()
                let stderr = Pipe()
                proc.standardOutput = stdout
                proc.standardError = stderr

                var timedOut = false
                let timeoutItem = DispatchWorkItem {
                    guard proc.isRunning else { return }
                    timedOut = true
                    proc.terminate()
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
                        if proc.isRunning {
                            kill(proc.processIdentifier, SIGKILL)
                        }
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60.0, execute: timeoutItem)

                do {
                    try proc.run()
                    // Drain stdout and stderr concurrently BEFORE waitUntilExit() to prevent OS pipe deadlock
                    var outData = Data()
                    var errData = Data()
                    let ioGroup = DispatchGroup()
                    ioGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outData = stdout.fileHandleForReading.readDataToEndOfFile()
                        ioGroup.leave()
                    }
                    ioGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errData = stderr.fileHandleForReading.readDataToEndOfFile()
                        ioGroup.leave()
                    }
                    ioGroup.wait()
                    proc.waitUntilExit()
                    timeoutItem.cancel()

                    if timedOut {
                        continuation.resume(throwing: LocalWhisperError.transcriptionFailed(L10n.t("err_whisper_cli_timeout")))
                        return
                    }

                    let raw = String(data: outData, encoding: .utf8) ?? ""
                    let cleaned = Self.cleanTranscript(raw, isNearSilent: isNearSilent)
                    if proc.terminationStatus == 0 && !cleaned.isEmpty {
                        continuation.resume(returning: cleaned)
                    } else if cleaned.isEmpty && proc.terminationStatus == 0 {
                        continuation.resume(throwing: LocalWhisperError.emptyResponse)
                    } else {
                        // On unexpected CLI crash, verify model SHA-256 to surface corruption clearly
                        if !model.expectedSHA256.isEmpty,
                           let actual = LocalASRModelManager.sha256Hex(of: URL(fileURLWithPath: modelPath)),
                           actual.lowercased() != model.expectedSHA256.lowercased() {
                            continuation.resume(throwing: LocalWhisperError.transcriptionFailed(
                                String(format: L10n.t("err_model_corrupted_fmt"), model.displayName)
                            ))
                            return
                        }
                        let errText = String(data: errData, encoding: .utf8) ?? "Exit \(proc.terminationStatus)"
                        continuation.resume(throwing: LocalWhisperError.transcriptionFailed(AppLogger.sanitizeForLog(String(errText.suffix(160)), maxLength: 160)))
                    }
                } catch {
                    timeoutItem.cancel()
                    continuation.resume(throwing: LocalWhisperError.transcriptionFailed(error.localizedDescription))
                }
            }
        }
    }

    private static func isClauseNearSilent(_ samples: [Int16]) -> Bool {
        guard !samples.isEmpty else { return true }
        var sumSq: Int64 = 0
        samples.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            for i in 0..<buf.count {
                let v = Int64(base[i])
                sumSq &+= v &* v
            }
        }
        let rms = sqrt(Double(sumSq) / Double(samples.count))
        return rms < 180.0
    }

    public static func cleanTranscript(_ raw: String, isNearSilent: Bool = false) -> String {
        let stripped = raw
            .replacingOccurrences(of: "[BLANK_AUDIO]", with: "")
            .replacingOccurrences(of: "(blank audio)", with: "")
            .replacingOccurrences(of: "[MUSIC]", with: "")
            .replacingOccurrences(of: "[APPLAUSE]", with: "")
            .replacingOccurrences(of: "[SILENCE]", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Unmistakable YouTube/subtitle phantom hallucinations dropped unconditionally
        let unconditionalPhantoms: Set<String> = [
            "Thanks for watching!", "Thanks for watching.",
            "ご視聴ありがとうございました。", "ご視聴ありがとうございました",
            "请不吝点赞 订阅 转发 打赏支持明镜与点点栏目",
            "字幕由 Amara.org 社群提供", "由 Amara.org 社群提供的字幕",
            "Subtitles by the Amara.org community"
        ]
        if unconditionalPhantoms.contains(stripped) {
            return ""
        }

        // Common real phrases that Whisper only hallucinates on near-silent clips
        if isNearSilent {
            let silenceOnlyPhantoms: Set<String> = [
                "Thank you.", "謝謝觀看", "谢谢观看"
            ]
            if silenceOnlyPhantoms.contains(stripped) {
                return ""
            }
        }
        return collapseRepetitionLoops(stripped)
    }

    private static let repetitionLoopRegex: NSRegularExpression = {
        // Collapses degenerate decoder loops where a 2..40 char phrase repeats 4+ times consecutively.
        do {
            return try NSRegularExpression(pattern: "(.{2,40}?)\\1{3,}", options: [.dotMatchesLineSeparators])
        } catch {
            preconditionFailure("Invalid repetition regex: \(error)")
        }
    }()

    /// Collapses pathological Whisper repetition loops (e.g. "谢谢谢谢谢谢谢谢" or "the same the same the same the same")
    /// down to a single clean occurrence.
    public static func collapseRepetitionLoops(_ text: String) -> String {
        guard text.count >= 8 else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return repetitionLoopRegex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "$1")
    }
}

private struct LocalWhisperJSONResponse: Decodable {
    let text: String
}
