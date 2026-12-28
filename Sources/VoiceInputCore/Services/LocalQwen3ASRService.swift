import AVFoundation
import Foundation

public enum LocalQwen3Error: LocalizedError, Equatable {
    case unsupportedArchitecture
    case microphoneNotAuthorized
    case runtimeNotInstalled
    case bootstrapFailed(String)
    case daemonUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedArchitecture:
            return "Local Qwen3-ASR (MLX) requires Apple Silicon (M1 or newer)."
        case .microphoneNotAuthorized:
            return "Microphone permission is not granted."
        case .runtimeNotInstalled:
            return "Local Qwen3-ASR MLX runtime is not installed yet. Click Install in Settings → Voice Engine."
        case .bootstrapFailed(let detail):
            return "Qwen3-ASR runtime setup failed: \(detail)"
        case .daemonUnavailable(let detail):
            return "Qwen3-ASR daemon unavailable: \(detail)"
        }
    }
}

/// Manages the isolated Apple Silicon MLX runtime (`uv` + Python 3.12 + `mlx-audio` + `onnxruntime` Silero VAD)
/// and embedded Unix-domain-socket streaming daemon for `Qwen3-ASR-0.6B-4bit`.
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
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("VoiceInput/qwen3-runtime", isDirectory: true)
    }

    public static var venvPythonURL: URL {
        runtimeSupportDir.appendingPathComponent("venv/bin/python")
    }

    public static var daemonScriptURL: URL {
        runtimeSupportDir.appendingPathComponent("qwen3_daemon.py")
    }

    public static var isRuntimeInstalled: Bool {
        guard isAppleSilicon else { return false }
        let stamp = runtimeSupportDir.appendingPathComponent("venv/.qwen3-ready")
        return FileManager.default.isExecutableFile(atPath: venvPythonURL.path) &&
               FileManager.default.fileExists(atPath: stamp.path)
    }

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
    private var daemonReady: Bool = false
    private var idleUnloadWorkItem: DispatchWorkItem?
    private static let idleUnloadSeconds: TimeInterval = 300

    /// True only when the local MLX daemon is running AND has finished loading Qwen3-ASR weights.
    /// Prevents connection-refused failures while the 400 MB model is still downloading or warming up.
    public var isDaemonReady: Bool {
        serverQueue.sync {
            daemonReady && (daemonProcess?.isRunning == true)
        }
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
            cfg.timeoutIntervalForRequest = 30
            cfg.timeoutIntervalForResource = 45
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

    /// One-click isolated runtime bootstrap: downloads standalone `uv` (with China mirror fallback),
    /// creates an isolated Python 3.12 venv, installs `mlx-audio` + `onnxruntime`, and writes the local daemon script.
    public static func installRuntime(
        source: ModelDownloadSource,
        onStatus: @escaping @Sendable (String) -> Void
    ) async throws {
        guard isAppleSilicon else { throw LocalQwen3Error.unsupportedArchitecture }
        let dir = runtimeSupportDir
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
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
        mkdir -p "$BIN_DIR"

        UV_BIN="$(command -v uv || true)"
        if [ -z "$UV_BIN" ] && [ -x "$BIN_DIR/uv" ]; then UV_BIN="$BIN_DIR/uv"; fi
        if [ -z "$UV_BIN" ] && [ -x "/opt/homebrew/bin/uv" ]; then UV_BIN="/opt/homebrew/bin/uv"; fi
        if [ -z "$UV_BIN" ]; then
          TMP_D="$(mktemp -d)"
          trap 'rm -rf "$TMP_D"' EXIT
          GH_URL="https://github.com/astral-sh/uv/releases/latest/download/uv-aarch64-apple-darwin.tar.gz"
          curl -fsSL --connect-timeout 15 --max-time 90 "$GH_URL" -o "$TMP_D/uv-aarch64-apple-darwin.tar.gz"
          curl -fsSL --connect-timeout 15 --max-time 30 "${GH_URL}.sha256" -o "$TMP_D/uv-aarch64-apple-darwin.tar.gz.sha256"
          (cd "$TMP_D" && shasum -a 256 -c uv-aarch64-apple-darwin.tar.gz.sha256)
          tar -xzf "$TMP_D/uv-aarch64-apple-darwin.tar.gz" -C "$TMP_D"
          mv "$TMP_D"/uv-aarch64-apple-darwin/uv "$BIN_DIR/uv"
          chmod +x "$BIN_DIR/uv"
          UV_BIN="$BIN_DIR/uv"
        fi

        "$UV_BIN" venv --clear --python 3.12 "$VENV_DIR"
        "$UV_BIN" pip install --python "$VENV_DIR/bin/python" --upgrade "mlx-audio" "onnxruntime" "numpy"
        touch "$VENV_DIR/.qwen3-ready"
        """

        onStatus("Preparing isolated MLX runtime (uv + Python 3.12 + mlx-audio)…")
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/bin/bash")
                proc.arguments = ["-c", script]
                var env = ProcessInfo.processInfo.environment
                env["HF_ENDPOINT"] = hfEndpoint
                proc.environment = env
                let pipe = Pipe()
                proc.standardError = pipe
                proc.standardOutput = pipe
                do {
                    try proc.run()
                    // Drain pipe BEFORE waitUntilExit to prevent classic 16-64KB pipe buffer deadlock (JD2-001)
                    let outData = pipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        let out = String(data: outData, encoding: .utf8) ?? ""
                        cont.resume(throwing: LocalQwen3Error.bootstrapFailed(String(out.suffix(300))))
                    }
                } catch {
                    cont.resume(throwing: LocalQwen3Error.bootstrapFailed(error.localizedDescription))
                }
            }
        }
        onStatus("Qwen3-ASR MLX runtime ready")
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

        // Streaming partial polling via local MLX Qwen3-ASR daemon (~450ms cadence)
        let langCode = language.whisperLanguageCode ?? "auto"
        let previewTask = Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: 550_000_000)
            var lastSampleCount = 0
            while !Task.isCancelled {
                guard let self = self else { return }
                let stillActive = self.stateQueue.sync { self.sessionLanguages[sessionID] != nil }
                guard stillActive else { return }

                let snap = self.recorder.snapshotSamples(sessionID: sessionID, maxSeconds: 16.0)
                if snap.count >= Int(FastPCMAudioRecorder.targetSampleRate * 0.35),
                   snap.count - lastSampleCount >= Int(FastPCMAudioRecorder.targetSampleRate * 0.25) {
                    lastSampleCount = snap.count
                    let wav = FastPCMAudioRecorder.encodeWAV(samples: snap, sampleRate: Int(FastPCMAudioRecorder.targetSampleRate))
                    if let text = try? await self.transcribeViaDaemon(wavData: wav, languageCode: langCode, isFinal: false) {
                        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        let activeNow = self.stateQueue.sync { self.sessionLanguages[sessionID] != nil }
                        if activeNow, !clean.isEmpty {
                            DispatchQueue.main.async { [weak self] in
                                self?.onPartialResult?(sessionID, clean)
                            }
                        }
                    }
                }
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
        }
        stateQueue.sync {
            livePreviewTasks[sessionID]?.cancel()
            livePreviewTasks[sessionID] = previewTask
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
            NSLog("VoiceInput Local Qwen3-ASR failed: \(error.localizedDescription)")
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

    private func ensureDaemonRunning() {
        guard Self.isRuntimeInstalled else { return }
        serverQueue.async { [weak self] in
            guard let self = self else { return }
            self.scheduleIdleUnloadLocked()
            if let proc = self.daemonProcess, proc.isRunning { return }
            self.terminateDaemonLocked()

            try? Self.writeDaemonScriptIfNeeded()
            let port = Int.random(in: 18210...18290)
            let proc = Process()
            proc.executableURL = Self.venvPythonURL
            proc.arguments = [Self.daemonScriptURL.path, "--port", String(port), "--model", Self.defaultModelRepo]
            var env = ProcessInfo.processInfo.environment
            env["HF_ENDPOINT"] = (self.settings.modelDownloadSource == .huggingFace)
                ? "https://huggingface.co"
                : "https://hf-mirror.com"
            proc.environment = env
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                self.daemonProcess = proc
                self.daemonPort = port
                self.daemonReady = false
                self.pollDaemonHealth(port: port)
            } catch {
                NSLog("VoiceInput failed to launch Qwen3-ASR MLX daemon: \(error.localizedDescription)")
            }
        }
    }

    private func pollDaemonHealth(port: Int) {
        Task.detached(priority: .utility) { [weak self] in
            guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return }
            for _ in 0..<120 {
                guard let self = self else { return }
                let stillSame: Bool = self.serverQueue.sync { self.daemonPort == port && (self.daemonProcess?.isRunning == true) }
                guard stillSame else { return }
                if let (data, resp) = try? await self.session.data(from: url),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   (json["ready"] as? Bool) == true {
                    self.serverQueue.sync { self.daemonReady = true }
                    return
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
        if let proc = daemonProcess, proc.isRunning {
            proc.terminate()
        }
        daemonProcess = nil
    }

    private func transcribeViaDaemon(wavData: Data, languageCode: String, isFinal: Bool) async throws -> String {
        let port: Int = serverQueue.sync {
            scheduleIdleUnloadLocked()
            return daemonPort
        }
        guard let url = URL(string: "http://127.0.0.1:\(port)/transcribe") else {
            throw LocalQwen3Error.daemonUnavailable("Invalid loopback URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        request.setValue(languageCode, forHTTPHeaderField: "X-VoiceInput-Lang")
        request.setValue(isFinal ? "1" : "0", forHTTPHeaderField: "X-VoiceInput-Final")
        request.httpBody = wavData

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw LocalQwen3Error.daemonUnavailable("HTTP error from Qwen3-ASR daemon")
        }
        struct Resp: Decodable { let text: String }
        return (try JSONDecoder().decode(Resp.self, from: data)).text
    }

    private static func writeDaemonScriptIfNeeded() throws {
        let script = """
        import argparse, json, os, tempfile, threading
        from http.server import BaseHTTPRequestHandler, HTTPServer

        _MODEL = None
        _READY = False
        _LOAD_ERR = None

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
                def do_GET(self):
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
                    if self.path != "/transcribe":
                        self.send_response(404); self.end_headers(); return
                    if not _READY or _MODEL is None:
                        err = json.dumps({"error": _LOAD_ERR or "model loading"}).encode("utf-8")
                        self.send_response(503); self.end_headers(); self.wfile.write(err); return
                    length = int(self.headers.get("Content-Length", "0"))
                    body = self.rfile.read(length)
                    tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
                    try:
                        tmp.write(body); tmp.close()
                        result = _MODEL.generate(tmp.name)
                        text = getattr(result, "text", str(result)).strip()
                        payload = json.dumps({"text": text}, ensure_ascii=False).encode("utf-8")
                        self.send_response(200)
                        self.send_header("Content-Type", "application/json; charset=utf-8")
                        self.send_header("Content-Length", str(len(payload)))
                        self.end_headers()
                        self.wfile.write(payload)
                    except Exception as e:
                        err = json.dumps({"error": str(e)}).encode("utf-8")
                        self.send_response(500); self.end_headers(); self.wfile.write(err)
                    finally:
                        try: os.unlink(tmp.name)
                        except OSError: pass

            HTTPServer(("127.0.0.1", args.port), Handler).serve_forever()

        if __name__ == "__main__":
            main()
        """
        try FileManager.default.createDirectory(at: runtimeSupportDir, withIntermediateDirectories: true)
        try script.write(to: daemonScriptURL, atomically: true, encoding: .utf8)
    }
}
