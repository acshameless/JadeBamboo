import Foundation

public struct DictationRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let text: String
    public let rawText: String?
    public let sourceAppName: String?
    public let engineLabel: String
    public let languageLabel: String
    public let latencyMs: Int

    public var hasDistinctRawText: Bool {
        guard let raw = rawText?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return false }
        return raw != text
    }

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        text: String,
        rawText: String? = nil,
        sourceAppName: String? = nil,
        engineLabel: String,
        languageLabel: String,
        latencyMs: Int
    ) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
        self.rawText = rawText
        self.sourceAppName = sourceAppName
        self.engineLabel = engineLabel
        self.languageLabel = languageLabel
        self.latencyMs = latencyMs
    }
}

public extension Notification.Name {
    static let voiceInputHistoryDidChange = Notification.Name("VoiceInput.historyDidChange")
}

/// Persisted store of recent dictations (default 100, configurable 50–500) for 青竹传音笺.
/// Stored in Application Support with owner-only (0600) permissions and Time Machine exclusion (SEC-P1-3),
/// with corrupt-JSON quarantine (.corrupt.bak, DATA-P1-28) and async serial IO persistence (I6-PERF-P3-05).
public final class DictationHistoryStore: @unchecked Sendable {
    public static let shared = DictationHistoryStore()
    public static let defaultMaxRecords = 100
    public static let maxStoredLength = 20_000

    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.voiceinput.history.io", qos: .utility)
    private let defaults: UserDefaults?
    private let storageFileURL: URL?
    private let storageKey = "VoiceInput.dictationHistory"
    private let corruptBackupKey = "VoiceInput.dictationHistory.corruptBackup"
    private var cache: [DictationRecord]

    public init(defaults: UserDefaults? = nil, storageFileURL: URL? = nil) {
        if let customDefaults = defaults {
            self.defaults = customDefaults
            self.storageFileURL = nil
            if let data = customDefaults.data(forKey: storageKey) {
                if let decoded = try? JSONDecoder().decode([DictationRecord].self, from: data) {
                    self.cache = decoded
                } else {
                    // DATA-P1-28: Quarantine corrupt payload instead of silently wiping.
                    customDefaults.set(data, forKey: corruptBackupKey)
                    AppLogger.storage.error("DictationHistoryStore: corrupt UserDefaults JSON quarantined.")
                    self.cache = []
                }
            } else {
                self.cache = []
            }
        } else {
            self.defaults = nil
            let fileURL = storageFileURL
                ?? AppLogger.appSupportDirectory().appendingPathComponent("dictation-history.json", isDirectory: false)
            self.storageFileURL = fileURL

            var loaded: [DictationRecord] = []
            let fm = FileManager.default
            if fm.fileExists(atPath: fileURL.path) {
                if let data = try? Data(contentsOf: fileURL) {
                    if let decoded = try? JSONDecoder().decode([DictationRecord].self, from: data) {
                        loaded = decoded
                    } else {
                        Self.quarantineCorruptFile(fileURL, rawData: data)
                    }
                }
            } else if storageFileURL == nil, let legacyData = UserDefaults.standard.data(forKey: storageKey) {
                // SEC-P1-3: Migrate legacy UserDefaults history to 0600 file before purging plaintext prefs.
                if let decoded = try? JSONDecoder().decode([DictationRecord].self, from: legacyData) {
                    loaded = decoded
                    Self.writeAtomicSecure(data: legacyData, to: fileURL)
                } else {
                    Self.quarantineCorruptFile(fileURL, rawData: legacyData)
                }
            }
            if storageFileURL == nil && UserDefaults.standard.object(forKey: storageKey) != nil {
                UserDefaults.standard.removeObject(forKey: storageKey)
            }
            self.cache = loaded
        }
    }

    public var records: [DictationRecord] {
        lock.lock()
        defer { lock.unlock() }
        return cache
    }

    /// Returns only the top `limit` records to avoid full array copies in menus (I6-PERF-P3-04).
    public func recentRecords(limit: Int) -> [DictationRecord] {
        lock.lock()
        defer { lock.unlock() }
        return Array(cache.prefix(max(0, limit)))
    }

    public func append(
        text: String,
        rawText: String? = nil,
        sourceAppName: String? = nil,
        engineLabel: String,
        languageLabel: String,
        latencyMs: Int
    ) {
        guard defaults != nil || AppSettings.shared.saveDictationHistory else { return }
        let trimmed = Self.clampLength(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !trimmed.isEmpty else { return }
        let trimmedRaw = rawText.map { Self.clampLength($0.trimmingCharacters(in: .whitespacesAndNewlines)) }

        let record = DictationRecord(
            text: trimmed,
            rawText: (trimmedRaw?.isEmpty == false) ? trimmedRaw : nil,
            sourceAppName: sourceAppName,
            engineLabel: engineLabel,
            languageLabel: languageLabel,
            latencyMs: max(0, latencyMs)
        )
        let limit = AppSettings.shared.historyLimit
        lock.lock()
        cache.insert(record, at: 0)
        if cache.count > limit {
            cache = Array(cache.prefix(limit))
        }
        let snapshot = cache
        lock.unlock()
        schedulePersist(snapshot)
        NotificationCenter.default.post(name: .voiceInputHistoryDidChange, object: self)
    }

    public func trimToLimit(_ limit: Int) {
        let clamped = max(1, limit)
        lock.lock()
        let changed = cache.count > clamped
        if changed {
            cache = Array(cache.prefix(clamped))
        }
        let snapshot = cache
        lock.unlock()
        if changed {
            schedulePersist(snapshot)
            NotificationCenter.default.post(name: .voiceInputHistoryDidChange, object: self)
        }
    }

    public func delete(id: UUID) {
        lock.lock()
        cache.removeAll(where: { $0.id == id })
        let snapshot = cache
        lock.unlock()
        schedulePersist(snapshot)
        NotificationCenter.default.post(name: .voiceInputHistoryDidChange, object: self)
    }

    public func clearAll() {
        lock.lock()
        cache.removeAll()
        let snapshot = cache
        lock.unlock()
        schedulePersist(snapshot)
        NotificationCenter.default.post(name: .voiceInputHistoryDidChange, object: self)
    }

    /// Exports all dictation history as pretty-printed JSON (I5-PROD-P2-05).
    public func exportJSON() throws -> Data {
        let snapshot = records
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(snapshot)
    }

    /// Exports all dictation history as readable Markdown (I5-PROD-P2-05).
    public func exportMarkdown() -> String {
        let snapshot = records
        let fmt = ISO8601DateFormatter()
        var lines = ["# JadeBamboo Dictation History (\(snapshot.count) entries)\n"]
        for rec in snapshot {
            lines.append("## \(fmt.string(from: rec.timestamp)) · \(rec.engineLabel) (\(rec.languageLabel), \(rec.latencyMs)ms)")
            if let app = rec.sourceAppName, !app.isEmpty {
                lines.append("_App: \(app)_")
            }
            lines.append("\n\(rec.text)\n")
            if rec.hasDistinctRawText, let raw = rec.rawText {
                lines.append("> Raw: \(raw)\n")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Waits for any queued background persistence to finish (for graceful quit & tests).
    public func flush() {
        ioQueue.sync {}
    }

    private func schedulePersist(_ snapshot: [DictationRecord]) {
        if let defaults = defaults {
            do {
                let data = try JSONEncoder().encode(snapshot)
                defaults.set(data, forKey: storageKey)
            } catch {
                AppLogger.storage.error("DictationHistoryStore encode failed: \(error.localizedDescription, privacy: .public)")
            }
            return
        }
        guard let fileURL = storageFileURL else { return }
        ioQueue.async {
            do {
                let data = try JSONEncoder().encode(snapshot)
                Self.writeAtomicSecure(data: data, to: fileURL)
            } catch {
                AppLogger.storage.error("DictationHistoryStore persist failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static func clampLength(_ s: String) -> String {
        guard s.count > maxStoredLength else { return s }
        return String(s.prefix(maxStoredLength))
    }

    private static func quarantineCorruptFile(_ fileURL: URL, rawData: Data) {
        let backupURL = fileURL.appendingPathExtension("corrupt.bak")
        writeAtomicSecure(data: rawData, to: backupURL)
        AppLogger.storage.error("DictationHistoryStore: corrupt JSON backed up to \(backupURL.lastPathComponent, privacy: .public)")
    }

    private static func writeAtomicSecure(data: Data, to fileURL: URL) {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try data.write(to: fileURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            var mutableURL = fileURL
            var rv = URLResourceValues()
            rv.isExcludedFromBackup = true
            try? mutableURL.setResourceValues(rv)
        } catch {
            AppLogger.storage.error("DictationHistoryStore write error: \(error.localizedDescription, privacy: .public)")
        }
    }
}
