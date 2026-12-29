import AVFoundation
import Darwin
import Foundation
import Security

public enum LocalQwen3Error: LocalizedError, Equatable {
    case unsupportedArchitecture
    case microphoneNotAuthorized
    case runtimeNotInstalled
    case bootstrapFailed(String)
    case daemonUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedArchitecture:
            return L10n.t("err_qwen3_arch")
        case .microphoneNotAuthorized:
            return L10n.t("err_mic_not_auth")
        case .runtimeNotInstalled:
            return L10n.t("err_qwen3_not_installed")
        case .bootstrapFailed(let detail):
            return String(format: L10n.t("err_qwen3_bootstrap_fmt"), detail)
        case .daemonUnavailable(let detail):
            return String(format: L10n.t("err_qwen3_daemon_fmt"), detail)
        }
    }
}

/// Manages the isolated Apple Silicon MLX runtime (`uv` + Python 3.12 + `mlx-audio` + `onnxruntime`)
/// and authenticated `127.0.0.1` loopback `ThreadingHTTPServer` daemon for `Qwen3-ASR-0.6B-4bit`.
/// Requires ZERO manual Python, Homebrew, or Xcode setup from the user.
public final class LocalQwen3ASRService: SpeechRecognizing, @unchecked Sendable {
    public var onPartialResult: ((UInt64, String) -> Void)?
    public var onAudioLevel: ((UInt64, Double) -> Void)?
    public var onError: ((UInt64, Error) -> Void)?

    public static let defaultModelRepo = "mlx-community/Qwen3-ASR-0.6B-4bit"

    public static var isAppleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    public static var runtimeSupportDir: URL {
        AppLogger.appSupportDirectory().appendingPathComponent("qwen3-runtime", isDirectory: true)
    }

    public static var venvPythonURL: URL {
        runtimeSupportDir.appendingPathComponent("venv/bin/python")
    }

    public static var daemonScriptURL: URL {
        runtimeSupportDir.appendingPathComponent("qwen3_daemon.py")
    }

    private static var pidFileURL: URL {
        AppLogger.appSupportDirectory().appendingPathComponent("qwen3-daemon.pid", isDirectory: false)
    }

    public static var isRuntimeInstalled: Bool {
        guard isAppleSilicon else { return false }
        let stamp = runtimeSupportDir.appendingPathComponent("venv/.qwen3-ready")
        return FileManager.default.isExecutableFile(atPath: venvPythonURL.path) &&
               FileManager.default.fileExists(atPath: stamp.path)
    }

    private static let installLock = NSLock()
    private static var activeInstallProcess: Process?

    private let settings: AppSettings
    private let recorder: FastPCMAudioRecorder
    private let session: URLSession
    private let stateQueue = DispatchQueue(label: "com.voiceinput.localqwen3.state")
    private let serverQueue = DispatchQueue(label: "com.voiceinput.localqwen3.server", qos: .utility)

    private var currentSessionID: UInt64 = 0
    private var sessionLanguages: [UInt64: RecognitionLanguage] = [:]
    private var livePreviewTasks: [UInt64: Task<Void, Never>] = [:]
    private var receivedProvisionalSessions: Set<UInt64> = []
    private var daemonProcess: Process?
    private var daemonPort: Int = 18282
    private var daemonToken: String = ""
    private var daemonReady: Bool = false
    private var lastLoadError: String?
    private var idleUnloadWorkItem: DispatchWorkItem?
    private static let idleUnloadSeconds: TimeInterval = 300

    /// True only when the local MLX daemon is running AND has finished loading Qwen3-ASR weights.
    /// Prevents connection-refused failures while the 400 MB model is still downloading or warming up.
    public var isDaemonReady: Bool {
        serverQueue.sync {
            daemonReady && (daemonProcess?.isRunning == true)
        }
    }

    public var currentLoadError: String? {
        serverQueue.sync { lastLoadError }
    }

    public init(
        settings: AppSettings = .shared,
        recorder: FastPCMAudioRecorder = FastPCMAudioRecorder(),
        session: URLSession? = nil
    ) {
        self.settings = settings
        self.recorder = recorder
        if let session = session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.urlCache = nil
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.timeoutIntervalForRequest = 90
            cfg.timeoutIntervalForResource = 150
            self.session = URLSession(configuration: cfg)
        }
    }

    deinit {
        shutdownDaemon()
    }

    public func prewarm() {
        recorder.prewarm()
        guard settings.asrEngine == .localQwen3, Self.isRuntimeInstalled else { return }
        ensureDaemonRunning()
    }

    public func shutdownDaemon() {
        serverQueue.sync {
            terminateDaemonLocked()
        }
    }

    /// Reaps any orphaned Qwen3 daemon left behind by a prior crash (verifying its executable path first).
    public static func reapOrphanedDaemon() {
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
            if exePath.contains("qwen3-runtime") || exePath.contains("python") {
                kill(pid, SIGTERM)
                AppLogger.asr.info("Reaped orphaned Qwen3 daemon pid=\(pid)")
            }
        }
        try? FileManager.default.removeItem(at: url)
    }

    public static func cancelRuntimeInstall() {
        installLock.lock()
        let proc = activeInstallProcess
        activeInstallProcess = nil
        installLock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    /// One-click isolated runtime bootstrap: checks disk space, downloads SHA-256-verified standalone `uv`,
    /// stages a fresh Python 3.12 venv (`venv.new`), verifies `mlx_audio` import, and atomically swaps into `venv`.
    public static func installRuntime(
        source: ModelDownloadSource,
        onStatus: @escaping @Sendable (String) -> Void
    ) async throws {
        guard isAppleSilicon else { throw LocalQwen3Error.unsupportedArchitecture }
        let dir = runtimeSupportDir
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // Pre-flight disk space check (require >= 1.5 GB free for Python + MLX + model weights)
        let requiredBytes: Int64 = 1_500_000_000
        if let freeBytes = AppLogger.availableDiskBytes(at: dir), freeBytes < requiredBytes {
            let needMB = Int(ceil(Double(requiredBytes) / 1_048_576.0))
            let freeMB = max(0, Int(Double(freeBytes) / 1_048_576.0))
            throw LocalQwen3Error.bootstrapFailed(String(format: L10n.t("err_disk_space_fmt"), needMB, freeMB))
        }

        try writeDaemonScriptIfNeeded()

        let hfEndpoint: String
        switch source {
        case .modelScope, .hfMirror:
            hfEndpoint = "https://hf-mirror.com"
        case .huggingFace:
            hfEndpoint = "https://huggingface.co"
        }

        let script = """
        set -euo pipefail
        SUPPORT_DIR="\(dir.path)"
        BIN_DIR="$SUPPORT_DIR/bin"
        VENV_DIR="$SUPPORT_DIR/venv"
        VENV_NEW="$SUPPORT_DIR/venv.new"
        VENV_OLD="$SUPPORT_DIR/venv.old"
        mkdir -p "$BIN_DIR" "$SUPPORT_DIR/hf-cache"

        UV_BIN="$(command -v uv || true)"
        if [ -z "$UV_BIN" ] && [ -x "$BIN_DIR/uv" ]; then UV_BIN="$BIN_DIR/uv"; fi
        if [ -z "$UV_BIN" ] && [ -x "/opt/homebrew/bin/uv" ]; then UV_BIN="/opt/homebrew/bin/uv"; fi
        if [ -z "$UV_BIN" ]; then
          TMP_D="$(mktemp -d)"
          trap 'rm -rf "$TMP_D"' EXIT
          GH_URL="https://github.com/astral-sh/uv/releases/latest/download/uv-aarch64-apple-darwin.tar.gz"
          curl -fsSL --retry 2 --connect-timeout 15 --max-time 90 "$GH_URL" -o "$TMP_D/uv-aarch64-apple-darwin.tar.gz"
          curl -fsSL --retry 2 --connect-timeout 15 --max-time 30 "${GH_URL}.sha256" -o "$TMP_D/uv-aarch64-apple-darwin.tar.gz.sha256"
          (cd "$TMP_D" && shasum -a 256 -c uv-aarch64-apple-darwin.tar.gz.sha256)
          tar -xzf "$TMP_D/uv-aarch64-apple-darwin.tar.gz" -C "$TMP_D"
          mv "$TMP_D"/uv-aarch64-apple-darwin/uv "$BIN_DIR/uv"
          chmod +x "$BIN_DIR/uv"
          UV_BIN="$BIN_DIR/uv"
        fi

        rm -rf "$VENV_NEW" "$VENV_OLD"
        "$UV_BIN" venv --clear --python 3.12 "$VENV_NEW"
        "$UV_BIN" pip install --python "$VENV_NEW/bin/python" --upgrade "mlx-audio" "onnxruntime" "numpy"
        "$VENV_NEW/bin/python" -c "import mlx_audio, onnxruntime, numpy"
        touch "$VENV_NEW/.qwen3-ready"

        if [ -d "$VENV_DIR" ]; then
          mv "$VENV_DIR" "$VENV_OLD"
        fi
        if ! mv "$VENV_NEW" "$VENV_DIR"; then
          [ -d "$VENV_OLD" ] && mv "$VENV_OLD" "$VENV_DIR"
          exit 1
        fi
        rm -rf "$VENV_OLD"
        """

        onStatus(L10n.t("status_qwen3_installing"))
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/bin/bash")
                proc.arguments = ["-c", script]
                var env = ProcessInfo.processInfo.environment
                env["HF_ENDPOINT"] = hfEndpoint
                env["HF_HOME"] = dir.appendingPathComponent("hf-cache", isDirectory: true).path
                proc.environment = env
                let pipe = Pipe()
                proc.standardError = pipe
                proc.standardOutput = pipe

                installLock.lock()
                activeInstallProcess?.terminate()
                activeInstallProcess = proc
                installLock.unlock()

                var timedOut = false
                let timeoutItem = DispatchWorkItem {
                    if proc.isRunning {
                        timedOut = true
                        proc.terminate()
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 600, execute: timeoutItem)

                do {
                    try proc.run()
                    // Drain pipe BEFORE waitUntilExit to prevent classic 16-64KB pipe buffer deadlock (JD2-001)
                    let outData = pipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    timeoutItem.cancel()

                    installLock.lock()
                    if activeInstallProcess === proc { activeInstallProcess = nil }
                    installLock.unlock()

                    if timedOut {
                        cont.resume(throwing: LocalQwen3Error.bootstrapFailed(L10n.t("err_qwen3_timeout")))
                    } else if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        let out = String(data: outData, encoding: .utf8) ?? ""
                        cont.resume(throwing: LocalQwen3Error.bootstrapFailed(AppLogger.sanitizeForLog(String(out.suffix(300)), maxLength: 240)))
                    }
                } catch {
                    timeoutItem.cancel()
                    installLock.lock()
                    if activeInstallProcess === proc { activeInstallProcess = nil }
                    installLock.unlock()
                    cont.resume(throwing: LocalQwen3Error.bootstrapFailed(error.localizedDescription))
                }
            }
        }
        onStatus(L10n.t("status_qwen3_ready"))
    }

    public func startRecording(language: RecognitionLanguage) throws -> UInt64 {
        guard Self.isAppleSilicon else { throw LocalQwen3Error.unsupportedArchitecture }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw LocalQwen3Error.microphoneNotAuthorized
        }
        guard Self.isRuntimeInstalled else {
            throw LocalQwen3Error.runtimeNotInstalled
        }

        ensureDaemonRunning()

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

        // Only poll the daemon for sliding-window live previews if explicitly enabled (off by default to save GPU/battery)
        if settings.provisionalPreviewEnabled {
            let langCode = language.whisperLanguageCode ?? "auto"
            let previewTask = Task.detached(priority: .utility) { [weak self] in
                try? await Task.sleep(nanoseconds: 750_000_000)
                var lastSampleCount = 0
                while !Task.isCancelled {
                    guard let self = self else { return }
                    let (stillActive, hasApplePreview): (Bool, Bool) = self.stateQueue.sync {
                        (self.sessionLanguages[sessionID] != nil, self.receivedProvisionalSessions.contains(sessionID))
                    }
                    guard stillActive, !hasApplePreview else { return }

                    let snap = self.recorder.snapshotSamples(sessionID: sessionID, maxSeconds: 16.0)
                    if snap.count >= Int(FastPCMAudioRecorder.targetSampleRate * 0.45),
                       snap.count - lastSampleCount >= Int(FastPCMAudioRecorder.targetSampleRate * 0.35) {
                        lastSampleCount = snap.count
                        let wav = FastPCMAudioRecorder.encodeWAV(samples: snap, sampleRate: Int(FastPCMAudioRecorder.targetSampleRate))
                        if let text = try? await self.transcribeViaDaemon(wavData: wav, languageCode: langCode, isFinal: false) {
                            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            let activeNow = self.stateQueue.sync {
                                self.sessionLanguages[sessionID] != nil && !self.receivedProvisionalSessions.contains(sessionID)
                            }
                            if activeNow, !clean.isEmpty {
                                DispatchQueue.main.async { [weak self] in
                                    self?.onPartialResult?(sessionID, clean)
                                }
                            }
                        }
                    }
                    try? await Task.sleep(nanoseconds: 700_000_000)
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
        let trimmed = FastPCMAudioRecorder.trimSilence(samples: rawSamples)
        guard trimmed.count >= Int(FastPCMAudioRecorder.targetSampleRate * 0.12) else {
            return SpeechRecognitionOutcome(text: "", isFinal: true, timedOut: false)
        }
        let enhanced = FastPCMAudioRecorder.enhanceSpeechForASR(samples: trimmed)
        let langCode = stateQueue.sync {
            sessionLanguages.removeValue(forKey: sessionID)?.whisperLanguageCode
        } ?? "auto"

        let wav = FastPCMAudioRecorder.encodeWAV(samples: enhanced, sampleRate: Int(FastPCMAudioRecorder.targetSampleRate))
        do {
            let text = try await transcribeViaDaemon(wavData: wav, languageCode: langCode, isFinal: true)
            return SpeechRecognitionOutcome(text: text.trimmingCharacters(in: .whitespacesAndNewlines), isFinal: true, timedOut: false)
        } catch {
            AppLogger.recordError(code: "LOCAL_QWEN3_FAIL", summary: error.localizedDescription)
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

    // MARK: - Local MLX Daemon Lifecycle

    private static func generateDaemonToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess {
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        return UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    private func ensureDaemonRunning() {
        guard Self.isRuntimeInstalled else { return }
        serverQueue.async { [weak self] in
            guard let self = self else { return }
            self.scheduleIdleUnloadLocked()
            if let proc = self.daemonProcess, proc.isRunning { return }
            self.terminateDaemonLocked()
            Self.reapOrphanedDaemon()

            try? Self.writeDaemonScriptIfNeeded()
            // Dedicated port range 18200...18299 (disjoint from LocalWhisperService 18100...18199)
            let port = Int.random(in: 18200...18299)
            let token = Self.generateDaemonToken()
            let proc = Process()
            proc.executableURL = Self.venvPythonURL
            proc.arguments = [Self.daemonScriptURL.path, "--port", String(port), "--model", Self.defaultModelRepo]
            var env = ProcessInfo.processInfo.environment
            env["HF_ENDPOINT"] = (self.settings.modelDownloadSource == .huggingFace)
                ? "https://huggingface.co"
                : "https://hf-mirror.com"
            env["HF_HOME"] = Self.runtimeSupportDir.appendingPathComponent("hf-cache", isDirectory: true).path
            // Pass shared secret via environment (never via argv) so other local processes cannot inspect it via `ps`
            env["VOICEINPUT_DAEMON_TOKEN"] = token
            proc.environment = env
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                self.daemonProcess = proc
                self.daemonPort = port
                self.daemonToken = token
                self.daemonReady = false
                self.lastLoadError = nil
                try? "\(proc.processIdentifier)\n".write(to: Self.pidFileURL, atomically: true, encoding: .utf8)
                self.pollDaemonHealth(port: port, token: token)
            } catch {
                AppLogger.asr.error("Failed to launch Qwen3-ASR MLX daemon: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func pollDaemonHealth(port: Int, token: String) {
        Task.detached(priority: .utility) { [weak self] in
            guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return }
            for _ in 0..<120 {
                guard let self = self else { return }
                let stillSame: Bool = self.serverQueue.sync { self.daemonPort == port && (self.daemonProcess?.isRunning == true) }
                guard stillSame else { return }
                var req = URLRequest(url: url)
                req.setValue(token, forHTTPHeaderField: "X-VoiceInput-Token")
                if let (data, resp) = try? await self.session.data(for: req),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if (json["ready"] as? Bool) == true {
                        self.serverQueue.sync {
                            self.daemonReady = true
                            self.lastLoadError = nil
                        }
                        AppLogger.asr.info("Qwen3-ASR MLX daemon ready on 127.0.0.1:\(port)")
                        return
                    }
                    if let loadErr = json["error"] as? String, !loadErr.isEmpty {
                        let cleanErr = AppLogger.sanitizeForLog(loadErr, maxLength: 180)
                        self.serverQueue.sync { self.lastLoadError = cleanErr }
                        AppLogger.recordError(code: "QWEN3_LOAD_ERR", summary: cleanErr)
                        return
                    }
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private func scheduleIdleUnloadLocked() {
        idleUnloadWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.terminateDaemonLocked()
        }
        idleUnloadWorkItem = work
        serverQueue.asyncAfter(deadline: .now() + Self.idleUnloadSeconds, execute: work)
    }

    private func terminateDaemonLocked() {
        idleUnloadWorkItem?.cancel()
        idleUnloadWorkItem = nil
        daemonReady = false
        daemonToken = ""
        if let proc = daemonProcess, proc.isRunning {
            proc.terminate()
        }
        daemonProcess = nil
        try? FileManager.default.removeItem(at: Self.pidFileURL)
    }

    private func transcribeViaDaemon(wavData: Data, languageCode: String, isFinal: Bool) async throws -> String {
        let (port, token): (Int, String) = serverQueue.sync {
            scheduleIdleUnloadLocked()
            return (daemonPort, daemonToken)
        }
        guard let url = URL(string: "http://127.0.0.1:\(port)/transcribe") else {
            throw LocalQwen3Error.daemonUnavailable("Invalid loopback URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        request.setValue(token, forHTTPHeaderField: "X-VoiceInput-Token")
        request.setValue(languageCode, forHTTPHeaderField: "X-VoiceInput-Lang")
        request.setValue(isFinal ? "1" : "0", forHTTPHeaderField: "X-VoiceInput-Final")
        request.httpBody = wavData

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LocalQwen3Error.daemonUnavailable(L10n.t("err_malformed_response"))
        }
        guard (200...299).contains(http.statusCode) else {
            if let errObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errMsg = errObj["error"] as? String, !errMsg.isEmpty {
                throw LocalQwen3Error.daemonUnavailable(AppLogger.sanitizeForLog(errMsg, maxLength: 160))
            }
            throw LocalQwen3Error.daemonUnavailable("HTTP \(http.statusCode)")
        }
        struct Resp: Decodable { let text: String }
        do {
            return (try JSONDecoder().decode(Resp.self, from: data)).text
        } catch {
            throw LocalQwen3Error.daemonUnavailable(L10n.t("err_malformed_response"))
        }
    }

    private static func writeDaemonScriptIfNeeded() throws {
        let script = """
        import argparse, hmac, json, os, tempfile, threading
        from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

        _MODEL = None
        _READY = False
        _LOAD_ERR = None
        _INFER_LOCK = threading.Lock()
        _AUTH_TOKEN = os.environ.get("VOICEINPUT_DAEMON_TOKEN", "")

        def load_bg(model_id):
            global _MODEL, _READY, _LOAD_ERR
            try:
                from mlx_audio.stt.utils import load_model
                _MODEL = load_model(model_id)
                _READY = True
            except Exception as e:
                _LOAD_ERR = str(e)

        def main():
            parser = argparse.ArgumentParser()
            parser.add_argument("--port", type=int, default=18282)
            parser.add_argument("--model", type=str, default="mlx-community/Qwen3-ASR-0.6B-4bit")
            args = parser.parse_args()
            threading.Thread(target=load_bg, args=(args.model,), daemon=True).start()

            class Handler(BaseHTTPRequestHandler):
                def log_message(self, format, *a):
                    pass
                def _authorized(self):
                    if not _AUTH_TOKEN:
                        return True
                    got = self.headers.get("X-VoiceInput-Token", "")
                    return hmac.compare_digest(got, _AUTH_TOKEN)
                def do_GET(self):
                    if not self._authorized():
                        self.send_response(403); self.end_headers(); return
                    if self.path == "/health":
                        payload = json.dumps({"ready": _READY, "error": _LOAD_ERR}).encode("utf-8")
                        self.send_response(200)
                        self.send_header("Content-Type", "application/json")
                        self.send_header("Content-Length", str(len(payload)))
                        self.end_headers()
                        self.wfile.write(payload)
                        return
                    self.send_response(404); self.end_headers()
                def do_POST(self):
                    if not self._authorized():
                        self.send_response(403); self.end_headers(); return
                    if self.path != "/transcribe":
                        self.send_response(404); self.end_headers(); return
                    if not _READY or _MODEL is None:
                        err = json.dumps({"error": _LOAD_ERR or "model loading"}).encode("utf-8")
                        self.send_response(503)
                        self.send_header("Content-Type", "application/json")
                        self.send_header("Content-Length", str(len(err)))
                        self.end_headers()
                        self.wfile.write(err); return
                    length = int(self.headers.get("Content-Length", "0"))
                    body = self.rfile.read(length)
                    tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
                    try:
                        tmp.write(body); tmp.close()
                        with _INFER_LOCK:
                            # Chunk at ~28s low-energy pauses so long speech never truncates early tokens
                            result = _MODEL.generate(tmp.name, chunk_duration=28.0)
                        text = getattr(result, "text", str(result)).strip()
                        payload = json.dumps({"text": text}, ensure_ascii=False).encode("utf-8")
                        self.send_response(200)
                        self.send_header("Content-Type", "application/json; charset=utf-8")
                        self.send_header("Content-Length", str(len(payload)))
                        self.end_headers()
                        self.wfile.write(payload)
                    except Exception as e:
                        err = json.dumps({"error": str(e)}).encode("utf-8")
                        self.send_response(500)
                        self.send_header("Content-Type", "application/json")
                        self.send_header("Content-Length", str(len(err)))
                        self.end_headers()
                        self.wfile.write(err)
                    finally:
                        try: os.unlink(tmp.name)
                        except OSError: pass

            ThreadingHTTPServer(("127.0.0.1", args.port), Handler).serve_forever()

        if __name__ == "__main__":
            main()
        """
        try FileManager.default.createDirectory(at: runtimeSupportDir, withIntermediateDirectories: true)
        try script.write(to: daemonScriptURL, atomically: true, encoding: .utf8)
    }
}
