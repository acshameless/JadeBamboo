import CryptoKit
import Foundation

public enum LocalModelDownloadState: Equatable, Sendable {
    case notInstalled
    case downloading(progress: Double, receivedMB: Double, totalMB: Double)
    case installed
    case failed(String)
}

/// Manages on-device GGML Whisper models in `~/Library/Application Support/VoiceInput/Models/`
/// and discovers the local `whisper-server` / `whisper-cli` runtime binaries.
public final class LocalASRModelManager: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    public static let shared = LocalASRModelManager()

    public let modelsDirectory: URL

    private let lock = NSLock()
    private var activeTasks: [String: URLSessionDownloadTask] = [:]
    private var resumeDataByModel: [String: Data] = [:]
    private var progressHandlers: [String: (Double, Double, Double) -> Void] = [:]
    private var completionHandlers: [String: (Result<URL, Error>) -> Void] = [:]
    private var remainingFallbacks: [String: [ModelDownloadSource]] = [:]
    private static let brewLock = NSLock()
    private static var activeBrewProcess: Process?
    private lazy var downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 3600
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    public init(modelsDirectory: URL? = nil) {
        if let dir = modelsDirectory {
            self.modelsDirectory = dir
        } else {
            self.modelsDirectory = AppLogger.appSupportDirectory().appendingPathComponent("Models", isDirectory: true)
        }
        super.init()
        try? FileManager.default.createDirectory(at: self.modelsDirectory, withIntermediateDirectories: true)
    }

    public func modelURL(for model: LocalWhisperModel) -> URL {
        modelsDirectory.appendingPathComponent(model.filename)
    }

    public func isInstalled(_ model: LocalWhisperModel) -> Bool {
        let path = modelURL(for: model).path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? Int64 else {
            return false
        }
        return size >= model.expectedMinBytes
    }

    public func installedModelURL(id: String) -> URL? {
        let model = LocalWhisperModel.find(id: id)
        guard isInstalled(model) else { return nil }
        return modelURL(for: model)
    }

    public func firstInstalledModel() -> LocalWhisperModel? {
        LocalWhisperModel.catalog.first(where: { isInstalled($0) })
    }

    public func isDownloading(_ modelID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeTasks[modelID] != nil
    }

    public func deleteModel(_ model: LocalWhisperModel) throws {
        cancelDownload(modelID: model.id)
        lock.lock()
        resumeDataByModel.removeValue(forKey: model.id)
        lock.unlock()
        let url = modelURL(for: model)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    public func download(
        model: LocalWhisperModel,
        source: ModelDownloadSource = .defaultSource,
        onProgress: @escaping @Sendable (Double, Double, Double) -> Void,
        onCompletion: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        cancelDownload(modelID: model.id)
        try? FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)

        // Pre-flight disk space check (require model minimum + 500 MB safety headroom)
        let requiredBytes = model.expectedMinBytes + 500_000_000
        if let freeBytes = AppLogger.availableDiskBytes(at: modelsDirectory), freeBytes < requiredBytes {
            let needMB = Int(ceil(Double(requiredBytes) / 1_048_576.0))
            let freeMB = max(0, Int(Double(freeBytes) / 1_048_576.0))
            let err = NSError(
                domain: "VoiceInput.Download",
                code: -10,
                userInfo: [NSLocalizedDescriptionKey: String(format: L10n.t("err_disk_space_fmt"), needMB, freeMB)]
            )
            DispatchQueue.main.async { onCompletion(.failure(err)) }
            return
        }

        let url = model.downloadURL(for: source)
        lock.lock()
        let cachedResume = resumeDataByModel.removeValue(forKey: model.id)
        let task: URLSessionDownloadTask
        if let resumeData = cachedResume {
            task = downloadSession.downloadTask(withResumeData: resumeData)
        } else {
            task = downloadSession.downloadTask(with: url)
        }
        task.taskDescription = model.id

        activeTasks[model.id] = task
        progressHandlers[model.id] = onProgress
        completionHandlers[model.id] = onCompletion
        remainingFallbacks[model.id] = source.fallbackSources
        lock.unlock()

        task.resume()
    }

    public func cancelDownload(modelID: String) {
        lock.lock()
        let task = activeTasks.removeValue(forKey: modelID)
        progressHandlers.removeValue(forKey: modelID)
        completionHandlers.removeValue(forKey: modelID)
        remainingFallbacks.removeValue(forKey: modelID)
        lock.unlock()
        task?.cancel(byProducingResumeData: { [weak self] data in
            guard let self = self, let data = data, !data.isEmpty else { return }
            self.lock.lock()
            if self.activeTasks[modelID] == nil {
                self.resumeDataByModel[modelID] = data
            }
            self.lock.unlock()
        })
    }

    // MARK: - Runtime Binary Discovery

    public static func findWhisperServerBinary() -> URL? {
        findBinary(named: "whisper-server")
    }

    public static func findWhisperCLIBinary() -> URL? {
        findBinary(named: "whisper-cli")
    }

    public static var isRuntimeAvailable: Bool {
        findWhisperServerBinary() != nil || findWhisperCLIBinary() != nil
    }

    private static func findBinary(named name: String) -> URL? {
        var candidates: [String] = []
        if let resourcePath = Bundle.main.resourcePath {
            candidates.append((resourcePath as NSString).appendingPathComponent("bin/\(name)"))
            candidates.append((resourcePath as NSString).appendingPathComponent(name))
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ])
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    public static func sha256Hex(of fileURL: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1_048_576)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func findBrewBinary() -> URL? {
        for path in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] {
            if FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    /// Installs `whisper-cpp` via Homebrew in the background with a 300s timeout and cancellation support.
    public static func installRuntimeViaHomebrew(completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        guard let brewURL = findBrewBinary() else {
            completion(.failure(NSError(
                domain: "VoiceInput.LocalASR",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("err_brew_missing")]
            )))
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = brewURL
            process.arguments = ["install", "whisper-cpp"]
            var env = ProcessInfo.processInfo.environment
            env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
            env["HOMEBREW_NO_ENV_HINTS"] = "1"
            process.environment = env

            let pipe = Pipe()
            process.standardError = pipe
            process.standardOutput = pipe

            brewLock.lock()
            activeBrewProcess?.terminate()
            activeBrewProcess = process
            brewLock.unlock()

            var timedOut = false
            let timeoutItem = DispatchWorkItem {
                if process.isRunning {
                    timedOut = true
                    process.terminate()
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 300, execute: timeoutItem)

            do {
                try process.run()
                // Drain combined pipe BEFORE waitUntilExit() to prevent OS pipe buffer deadlock
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                timeoutItem.cancel()

                brewLock.lock()
                if activeBrewProcess === process { activeBrewProcess = nil }
                brewLock.unlock()

                if timedOut {
                    completion(.failure(NSError(
                        domain: "VoiceInput.LocalASR",
                        code: -4,
                        userInfo: [NSLocalizedDescriptionKey: L10n.t("err_brew_timeout")]
                    )))
                } else if process.terminationStatus == 0 && Self.isRuntimeAvailable {
                    completion(.success(()))
                } else {
                    let output = String(data: data, encoding: .utf8) ?? "brew install whisper-cpp failed"
                    let tail = AppLogger.sanitizeForLog(String(output.suffix(200)), maxLength: 180)
                    completion(.failure(NSError(
                        domain: "VoiceInput.LocalASR",
                        code: Int(process.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: tail]
                    )))
                }
            } catch {
                timeoutItem.cancel()
                brewLock.lock()
                if activeBrewProcess === process { activeBrewProcess = nil }
                brewLock.unlock()
                completion(.failure(error))
            }
        }
    }

    public static func cancelHomebrewInstall() {
        brewLock.lock()
        let proc = activeBrewProcess
        activeBrewProcess = nil
        brewLock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    // MARK: - URLSessionDownloadDelegate

    public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let modelID = downloadTask.taskDescription else { return }
        let model = LocalWhisperModel.find(id: modelID)
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : model.expectedMinBytes
        let progress = min(0.99, max(0.0, Double(totalBytesWritten) / Double(expected)))
        let receivedMB = Double(totalBytesWritten) / 1_048_576.0
        let totalMB = Double(expected) / 1_048_576.0

        lock.lock()
        let isCurrent = (activeTasks[modelID] === downloadTask)
        let handler = isCurrent ? progressHandlers[modelID] : nil
        lock.unlock()

        if let handler = handler {
            DispatchQueue.main.async {
                handler(progress, receivedMB, totalMB)
            }
        }
    }

    public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let modelID = downloadTask.taskDescription else { return }
        lock.lock()
        let isCurrent = (activeTasks[modelID] === downloadTask)
        lock.unlock()
        guard isCurrent else { return }

        let model = LocalWhisperModel.find(id: modelID)
        let dest = modelURL(for: model)

        // Verify HTTP 2xx before accepting downloaded file
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            handleDownloadFailure(
                modelID: modelID,
                forTask: downloadTask,
                error: NSError(
                    domain: "VoiceInput.Download",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode) downloading \(model.filename)"]
                )
            )
            return
        }

        // Move URLSession temp file to our own staged `.download` file synchronously before returning
        // from this delegate callback (Apple deletes `location` immediately after return), then verify
        // size + SHA-256 off the delegate queue and atomically swap into `dest`.
        let staged = modelsDirectory.appendingPathComponent("\(model.filename).\(UUID().uuidString).download")
        do {
            try FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: staged)
        } catch {
            handleDownloadFailure(modelID: modelID, forTask: downloadTask, error: error)
            return
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else {
                try? FileManager.default.removeItem(at: staged)
                return
            }
            do {
                let attrs = try FileManager.default.attributesOfItem(atPath: staged.path)
                let size = (attrs[.size] as? Int64) ?? 0
                guard size >= model.expectedMinBytes else {
                    try? FileManager.default.removeItem(at: staged)
                    throw NSError(
                        domain: "VoiceInput.Download",
                        code: -2,
                        userInfo: [NSLocalizedDescriptionKey: L10n.t("err_model_incomplete")]
                    )
                }

                if !model.expectedSHA256.isEmpty {
                    let actualHash = Self.sha256Hex(of: staged)
                    guard actualHash?.lowercased() == model.expectedSHA256.lowercased() else {
                        try? FileManager.default.removeItem(at: staged)
                        throw NSError(
                            domain: "VoiceInput.Download",
                            code: -3,
                            userInfo: [NSLocalizedDescriptionKey: String(format: L10n.t("err_model_sha256_fmt"), model.filename)]
                        )
                    }
                }

                // Re-check task identity right before atomic swap so a cancelled download never commits
                self.lock.lock()
                let stillCurrent = (self.activeTasks[modelID] === downloadTask)
                guard stillCurrent else {
                    self.lock.unlock()
                    try? FileManager.default.removeItem(at: staged)
                    return
                }
                self.lock.unlock()

                if FileManager.default.fileExists(atPath: dest.path) {
                    _ = try FileManager.default.replaceItemAt(dest, withItemAt: staged)
                } else {
                    try FileManager.default.moveItem(at: staged, to: dest)
                }

                self.lock.lock()
                self.activeTasks.removeValue(forKey: modelID)
                self.resumeDataByModel.removeValue(forKey: modelID)
                self.progressHandlers.removeValue(forKey: modelID)
                let completion = self.completionHandlers.removeValue(forKey: modelID)
                self.remainingFallbacks.removeValue(forKey: modelID)
                self.lock.unlock()

                if let completion = completion {
                    DispatchQueue.main.async {
                        completion(.success(dest))
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: staged)
                self.handleDownloadFailure(modelID: modelID, forTask: downloadTask, error: error)
            }
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, let modelID = task.taskDescription else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        handleDownloadFailure(modelID: modelID, forTask: task, error: error)
    }

    private func handleDownloadFailure(modelID: String, forTask task: URLSessionTask, error: Error) {
        let model = LocalWhisperModel.find(id: modelID)

        // Automatically try remaining fallback sources (e.g. ModelScope -> HF-Mirror -> Hugging Face)
        lock.lock()
        guard activeTasks[modelID] === task else {
            lock.unlock()
            return
        }
        resumeDataByModel.removeValue(forKey: modelID)
        var fallbacks = remainingFallbacks[modelID] ?? []
        let completion = completionHandlers[modelID]
        if !fallbacks.isEmpty && completion != nil {
            let nextSource = fallbacks.removeFirst()
            remainingFallbacks[modelID] = fallbacks
            let fallbackTask = downloadSession.downloadTask(with: model.downloadURL(for: nextSource))
            fallbackTask.taskDescription = modelID
            activeTasks[modelID] = fallbackTask
            lock.unlock()
            fallbackTask.resume()
            return
        }

        activeTasks.removeValue(forKey: modelID)
        progressHandlers.removeValue(forKey: modelID)
        completionHandlers.removeValue(forKey: modelID)
        remainingFallbacks.removeValue(forKey: modelID)
        lock.unlock()

        if let completion = completion {
            DispatchQueue.main.async {
                completion(.failure(error))
            }
        }
    }
}
