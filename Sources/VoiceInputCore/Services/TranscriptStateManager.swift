import Foundation

/// Immutable snapshot of a streaming dictation session's transcript state.
/// Strictly separates `stablePrefix` (confirmed, non-jittering) from `partialTail` (live hypothesis).
public struct TranscriptSnapshot: Equatable, Sendable {
    public let sessionId: UInt64
    public let revision: UInt64
    public let stablePrefix: String
    public let partialTail: String
    public let finalText: String?

    public var displayText: String {
        if let finalText = finalText { return finalText }
        return stablePrefix + partialTail
    }
}

/// Manages monotonic Partial / Stable / Final transcript revisions for a dictation session.
/// Uses Local Agreement (2 consecutive matching prefixes) to promote text into `stablePrefix`
/// so streaming HUD captions never jump or flicker backward.
public final class TranscriptStateManager: @unchecked Sendable {
    private let lock = NSLock()
    private var activeSessionId: UInt64 = 0
    private var revision: UInt64 = 0
    private var stablePrefix: String = ""
    private var partialTail: String = ""
    private var previousHypothesis: String = ""
    private var finalText: String? = nil

    public init() {}

    public func startSession(_ sessionId: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        activeSessionId = sessionId
        revision = 0
        stablePrefix = ""
        partialTail = ""
        previousHypothesis = ""
        finalText = nil
    }

    /// Accepts a live partial hypothesis. Rejects stale session IDs cleanly.
    @discardableResult
    public func acceptPartial(sessionId: UInt64, hypothesis: String, explicitStablePrefix: String? = nil) -> TranscriptSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard sessionId == activeSessionId, finalText == nil else { return nil }

        let cleaned = hypothesis.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        if let explicit = explicitStablePrefix, !explicit.isEmpty, cleaned.hasPrefix(explicit) {
            if explicit.count >= stablePrefix.count || !cleaned.hasPrefix(stablePrefix) {
                stablePrefix = explicit
            }
            partialTail = String(cleaned.dropFirst(stablePrefix.count))
        } else {
            // Local Agreement stabilization: longest common prefix between previous and current hypothesis
            let lcp = Self.longestCommonPrefix(previousHypothesis, cleaned)
            if lcp.count > stablePrefix.count && cleaned.hasPrefix(stablePrefix) {
                stablePrefix = lcp
            } else if !cleaned.hasPrefix(stablePrefix) {
                // Model revised earlier words significantly; rebase cleanly without duplicating text
                stablePrefix = Self.longestCommonPrefix(stablePrefix, cleaned)
            }
            partialTail = String(cleaned.dropFirst(stablePrefix.count))
        }

        previousHypothesis = cleaned
        revision &+= 1
        return TranscriptSnapshot(
            sessionId: sessionId,
            revision: revision,
            stablePrefix: stablePrefix,
            partialTail: partialTail,
            finalText: nil
        )
    }

    @discardableResult
    public func commitFinal(sessionId: UInt64, text: String) -> TranscriptSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard sessionId == activeSessionId else { return nil }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        stablePrefix = cleaned
        partialTail = ""
        finalText = cleaned
        revision &+= 1
        return TranscriptSnapshot(
            sessionId: sessionId,
            revision: revision,
            stablePrefix: cleaned,
            partialTail: "",
            finalText: cleaned
        )
    }

    public func cancelSession(_ sessionId: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        guard sessionId == activeSessionId else { return }
        activeSessionId = 0
        stablePrefix = ""
        partialTail = ""
        previousHypothesis = ""
        finalText = nil
    }

    public func currentSnapshot() -> TranscriptSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return TranscriptSnapshot(
            sessionId: activeSessionId,
            revision: revision,
            stablePrefix: stablePrefix,
            partialTail: partialTail,
            finalText: finalText
        )
    }

    private static func longestCommonPrefix(_ a: String, _ b: String) -> String {
        guard !a.isEmpty, !b.isEmpty else { return "" }
        var idxA = a.startIndex
        var idxB = b.startIndex
        while idxA < a.endIndex && idxB < b.endIndex && a[idxA] == b[idxB] {
            idxA = a.index(after: idxA)
            idxB = b.index(after: idxB)
        }
        return String(a[..<idxA])
    }
}
