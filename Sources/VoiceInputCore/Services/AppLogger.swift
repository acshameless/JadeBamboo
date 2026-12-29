import Foundation
import MetricKit
import OSLog

/// Centralized structured logging, safe App Support storage, crash diagnostics,
/// disk-space pre-checks, and startup temp-file hygiene for JadeBamboo.
public enum AppLogger {
    public static let subsystem = "com.voiceinput.app"

    public static let audio = Logger(subsystem: subsystem, category: "audio")
    public static let asr = Logger(subsystem: subsystem, category: "asr")
    public static let llm = Logger(subsystem: subsystem, category: "llm")
    public static let hotkey = Logger(subsystem: subsystem, category: "hotkey")
    public static let inject = Logger(subsystem: subsystem, category: "inject")
    public static let settings = Logger(subsystem: subsystem, category: "settings")
    public static let storage = Logger(subsystem: subsystem, category: "storage")
    public static let lifecycle = Logger(subsystem: subsystem, category: "lifecycle")
    public static let update = Logger(subsystem: subsystem, category: "update")

    private static let diagLock = NSLock()
    private static var _lastErrorCode: String?
    private static var _lastErrorSummary: String?
    private static var _previousSessionCrashed = false

    public static var previousSessionCrashed: Bool {
        diagLock.lock()
        defer { diagLock.unlock() }
        return _previousSessionCrashed
    }

    public static func recordError(code: String, summary: String) {
        let safeSummary = sanitizeForLog(summary, maxLength: 180)
        diagLock.lock()
        _lastErrorCode = code
        _lastErrorSummary = safeSummary
        diagLock.unlock()
        lifecycle.error("[\(code, privacy: .public)] \(safeSummary, privacy: .private)")
    }

    public static func sanitizeForLog(_ text: String, maxLength: Int = 160) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.count <= maxLength { return collapsed }
        return String(collapsed.prefix(maxLength)) + "…"
    }

    /// Safe Application Support directory (`~/Library/Application Support/VoiceInput`)
    /// with owner-only permissions (0700) and Time Machine exclusion (`isExcludedFromBackup = true`).
    public static func appSupportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        var dir = base.appendingPathComponent("VoiceInput", isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? dir.setResourceValues(rv)
        return dir
    }

    /// Marks an active run on launch; if the marker already existed, the previous run terminated abnormally.
    public static func markLaunchAndCheckPreviousCrash() {
        let marker = appSupportDirectory().appendingPathComponent(".running.marker", isDirectory: false)
        let fm = FileManager.default
        let crashed = fm.fileExists(atPath: marker.path)
        diagLock.lock()
        _previousSessionCrashed = crashed
        diagLock.unlock()
        if crashed {
            lifecycle.warning("Previous JadeBamboo session did not shut down cleanly.")
        }
        let pidString = "\(ProcessInfo.processInfo.processIdentifier)\n"
        try? pidString.write(to: marker, atomically: true, encoding: .utf8)
    }

    public static func markCleanShutdown() {
        let marker = appSupportDirectory().appendingPathComponent(".running.marker", isDirectory: false)
        try? FileManager.default.removeItem(at: marker)
    }

    /// Queries available disk space for the volume hosting `directory`.
    public static func availableDiskBytes(at directory: URL) -> Int64? {
        let target = FileManager.default.fileExists(atPath: directory.path)
            ? directory
            : directory.deletingLastPathComponent()
        if let values = try? target.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let bytes = values.volumeAvailableCapacityForImportantUsage {
            return bytes
        }
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: target.path),
           let free = attrs[.systemFreeSize] as? NSNumber {
            return free.int64Value
        }
        return nil
    }

    /// Sweeps crash-orphaned `voiceinput-*.wav` / `jadebamboo-*.wav` temp files (>24h old)
    /// and stale `*.download` files in Models directory.
    public static func sweepOrphanedTempFiles() {
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            let cutoff = Date().addingTimeInterval(-24 * 3600)
            let tmpDir = fm.temporaryDirectory
            if let items = try? fm.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
                for url in items {
                    let name = url.lastPathComponent
                    guard (name.hasPrefix("voiceinput-") || name.hasPrefix("jadebamboo-")) && name.hasSuffix(".wav") else { continue }
                    let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    if modDate < cutoff {
                        try? fm.removeItem(at: url)
                    }
                }
            }
            let modelsDir = appSupportDirectory().appendingPathComponent("Models", isDirectory: true)
            if let items = try? fm.contentsOfDirectory(at: modelsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for url in items where url.pathExtension == "download" || url.pathExtension == "tmp" {
                    try? fm.removeItem(at: url)
                }
            }
        }
    }

    /// Generates a redacted diagnostic summary suitable for GitHub bug reports.
    public static func diagnosticSummary(
        axGranted: Bool,
        micGranted: Bool,
        speechGranted: Bool,
        activeEngine: String,
        hotkey: String
    ) -> String {
        diagLock.lock()
        let errCode = _lastErrorCode ?? "none"
        let errSummary = _lastErrorSummary ?? "none"
        let crashed = _previousSessionCrashed
        diagLock.unlock()

        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let ver = UpdateChecker.currentVersion
        let commit = UpdateChecker.currentCommit
        return """
        JadeBamboo Diagnostics
        - App Version: v\(ver) (\(commit))
        - macOS: \(os)
        - Active Engine: \(activeEngine)
        - Hotkey: \(hotkey)
        - Permissions: Accessibility=\(axGranted), Microphone=\(micGranted), Speech=\(speechGranted)
        - Previous Unclean Shutdown: \(crashed)
        - Last Error: [\(errCode)] \(errSummary)
        - Unified Log Cmd: log show --predicate 'subsystem == "com.voiceinput.app"' --last 15m --style compact
        """
    }
}

/// Captures macOS MetricKit crash diagnostics locally inside Application Support (zero cloud upload).
public final class LocalCrashDiagnosticsSubscriber: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    public static let shared = LocalCrashDiagnosticsSubscriber()

    public func start() {
        MXMetricManager.shared.add(self)
    }

    public func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let dir = AppLogger.appSupportDirectory().appendingPathComponent("crashes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let formatter = ISO8601DateFormatter()
        for payload in payloads {
            let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let file = dir.appendingPathComponent("diagnostic-\(stamp).json")
            let data = payload.jsonRepresentation()
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }
}
