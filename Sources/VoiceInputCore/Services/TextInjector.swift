import AppKit
import Carbon
import Foundation

public enum VoiceInputEventMarker {
    /// Dedicated eventSourceUserData marker for synthetic Cmd+V events posted by TextInjector.
    public static let syntheticEventTag: Int64 = 0x5649_4E50 // "VINP"
}

public enum TextInjectionOutcome: Equatable, Sendable {
    case injected(clipboardPreserved: Bool)
    case skippedEmpty
    case cancelled
    case failedFocusMismatch
    case failedCJKSwitch
    case failedClipboardWrite
    case failedEventCreation
}

@MainActor
public protocol TextInjecting: AnyObject {
    @discardableResult
    func inject(_ text: String, pressEnterAfterPaste: Bool, validateFocus: @escaping @MainActor () -> Bool) async -> TextInjectionOutcome
}

public extension TextInjecting {
    @discardableResult
    func inject(_ text: String, validateFocus: @escaping @MainActor () -> Bool) async -> TextInjectionOutcome {
        await inject(text, pressEnterAfterPaste: false, validateFocus: validateFocus)
    }
}

@MainActor
public final class TextInjector: TextInjecting {
    private struct PasteboardItemSnapshot {
        let dataByType: [NSPasteboard.PasteboardType: Data]
    }

    private struct ClipboardSnapshot {
        let items: [PasteboardItemSnapshot]
        let isValidForRestore: Bool
        let changeCountAtSnapshot: Int
    }

    private let cjkSwitchDelayNanoseconds: UInt64
    private let postPasteRetentionNanoseconds: UInt64

    public init(
        cjkSwitchDelayNanoseconds: UInt64 = 22_000_000,
        postPasteRetentionNanoseconds: UInt64 = 450_000_000
    ) {
        self.cjkSwitchDelayNanoseconds = cjkSwitchDelayNanoseconds
        self.postPasteRetentionNanoseconds = postPasteRetentionNanoseconds
    }

    /// Injects text into the currently focused input field via clipboard + Cmd+V.
    /// - Checks cancellation and focus before any clipboard/event side effect, including
    ///   immediately after the CJK input-source switch delay (zero suspension points before posting Cmd+V).
    /// - Once Cmd+V is posted, post-paste retention and clipboard/input-source cleanup run in an
    ///   uncancellable completion phase so cancelling a session never truncates the 220ms paste window.
    @discardableResult
    public func inject(
        _ text: String,
        validateFocus: @escaping @MainActor () -> Bool = { true }
    ) async -> TextInjectionOutcome {
        await inject(text, pressEnterAfterPaste: false, validateFocus: validateFocus)
    }

    @discardableResult
    public func inject(
        _ text: String,
        pressEnterAfterPaste: Bool,
        validateFocus: @escaping @MainActor () -> Bool = { true }
    ) async -> TextInjectionOutcome {
        guard !text.isEmpty else { return .skippedEmpty }
        guard !Task.isCancelled else { return .cancelled }
        guard validateFocus() else { return .failedFocusMismatch }

        // Detect CJK input method and temporarily switch to ASCII (ABC/US)
        var originalInputSource: TISInputSource?
        var switchedASCIISourceID: String?
        if let current = InputSourceManager.currentInputSource(),
           InputSourceManager.isCJKInputSource(current) {
            guard let asciiSource = InputSourceManager.findASCIIInputSource(),
                  InputSourceManager.selectInputSource(asciiSource) else {
                AppLogger.inject.warning("Failed to switch from CJK input source to ASCII before Cmd+V.")
                return .failedCJKSwitch
            }
            originalInputSource = current
            switchedASCIISourceID = InputSourceManager.inputSourceID(asciiSource)

            do {
                try await Task.sleep(nanoseconds: cjkSwitchDelayNanoseconds)
            } catch {
                restoreInputSourceIfNeeded(originalInputSource, expectedCurrentID: switchedASCIISourceID)
                return .cancelled
            }
        }

        // Final synchronous checks right before writing clipboard and posting Cmd+V (no await after this!)
        guard !Task.isCancelled else {
            restoreInputSourceIfNeeded(originalInputSource, expectedCurrentID: switchedASCIISourceID)
            return .cancelled
        }
        guard validateFocus() else {
            restoreInputSourceIfNeeded(originalInputSource, expectedCurrentID: switchedASCIISourceID)
            return .failedFocusMismatch
        }

        // Snapshot clipboard immediately before overwriting and verify changeCount consistency
        let pasteboard = NSPasteboard.general
        let savedClipboard = snapshotPasteboard(pasteboard)

        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Mark temporary dictation paste as transient/auto-generated so third-party
        // clipboard managers (Paste, Raycast, Maccy) do not pollute user history.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"))
        guard pasteboard.writeObjects([item]) else {
            AppLogger.inject.error("Failed to write text to NSPasteboard.")
            if savedClipboard.isValidForRestore {
                _ = restorePasteboard(pasteboard, snapshot: savedClipboard)
            }
            restoreInputSourceIfNeeded(originalInputSource, expectedCurrentID: switchedASCIISourceID)
            return .failedClipboardWrite
        }
        let injectedChangeCount = pasteboard.changeCount

        // Simulate Cmd+V (tagged with syntheticEventTag so FnKeyMonitor ignores our own event)
        guard postCommandV() else {
            if savedClipboard.isValidForRestore && pasteboard.changeCount == injectedChangeCount {
                _ = restorePasteboard(pasteboard, snapshot: savedClipboard)
            }
            restoreInputSourceIfNeeded(originalInputSource, expectedCurrentID: switchedASCIISourceID)
            return .failedEventCreation
        }

        // Uncancellable post-paste retention, optional auto-Enter, & restoration phase:
        let retentionDelay = postPasteRetentionNanoseconds
        let clipboardPreserved: Bool = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            if pressEnterAfterPaste {
                // Wait 95ms so Chromium/Electron/React controlled inputs finish hydrating Cmd+V before Return
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.095) { [weak self] in
                    guard let self = self, validateFocus() else { return }
                    _ = self.postReturnKey()
                }
            }
            let delaySeconds = Double(retentionDelay) / 1_000_000_000.0
            DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds) { [weak self] in
                var restored = false
                if let self = self {
                    self.restoreInputSourceIfNeeded(originalInputSource, expectedCurrentID: switchedASCIISourceID)
                    if pasteboard.changeCount == injectedChangeCount && savedClipboard.isValidForRestore {
                        restored = self.restorePasteboard(pasteboard, snapshot: savedClipboard)
                        if !restored {
                            AppLogger.inject.warning("Failed to restore original clipboard contents.")
                        }
                    }
                }
                continuation.resume(returning: restored)
            }
        }

        return .injected(clipboardPreserved: clipboardPreserved)
    }

    private func restoreInputSourceIfNeeded(_ original: TISInputSource?, expectedCurrentID: String?) {
        guard let original = original else { return }
        // Do not revert if the user manually switched to a different keyboard layout during retention
        if let expectedID = expectedCurrentID,
           let nowSource = InputSourceManager.currentInputSource(),
           let nowID = InputSourceManager.inputSourceID(nowSource),
           nowID != expectedID {
            return
        }
        if !InputSourceManager.selectInputSource(original) {
            AppLogger.inject.warning("Failed to restore original CJK input source.")
        }
    }

    private func postCommandV() -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        let vKeyCode = CGKeyCode(kVK_ANSI_V)

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return false
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.setIntegerValueField(.eventSourceUserData, value: VoiceInputEventMarker.syntheticEventTag)
        keyUp.setIntegerValueField(.eventSourceUserData, value: VoiceInputEventMarker.syntheticEventTag)

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }

    private func postReturnKey() -> Bool {
        let source = CGEventSource(stateID: .privateState)
        let returnKeyCode = CGKeyCode(kVK_Return)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: returnKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: returnKeyCode, keyDown: false) else {
            return false
        }
        // Explicitly clear modifier flags so Return never inherits Cmd from the preceding Cmd+V
        keyDown.flags = []
        keyUp.flags = []
        keyDown.setIntegerValueField(.eventSourceUserData, value: VoiceInputEventMarker.syntheticEventTag)
        keyUp.setIntegerValueField(.eventSourceUserData, value: VoiceInputEventMarker.syntheticEventTag)
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }

    private static let maxSnapshotTotalBytes = 2 * 1024 * 1024 // 2 MB cap to avoid MainActor stalls
    private static let skippedHeavyOrPromisedTypes: Set<String> = [
        "public.tiff",
        "public.png",
        "public.jpeg",
        "com.adobe.pdf",
        "com.apple.pict",
        "com.apple.NSFilePromiseItemMetaData",
        "com.apple.pasteboard.promised-file-content-type",
        "com.apple.pasteboard.promised-file-url"
    ]

    private func snapshotPasteboard(_ pasteboard: NSPasteboard) -> ClipboardSnapshot {
        let startChangeCount = pasteboard.changeCount
        guard let items = pasteboard.pasteboardItems, !items.isEmpty else {
            let valid = (pasteboard.changeCount == startChangeCount)
            return ClipboardSnapshot(items: [], isValidForRestore: valid, changeCountAtSnapshot: startChangeCount)
        }

        var snapshots: [PasteboardItemSnapshot] = []
        var hasUnreadable = false
        var totalBytes = 0

        for item in items {
            var map: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                let raw = type.rawValue
                if Self.skippedHeavyOrPromisedTypes.contains(raw) || raw.localizedCaseInsensitiveContains("promise") {
                    hasUnreadable = true
                    continue
                }
                if let data = item.data(forType: type) {
                    totalBytes += data.count
                    if totalBytes > Self.maxSnapshotTotalBytes {
                        return ClipboardSnapshot(items: [], isValidForRestore: false, changeCountAtSnapshot: startChangeCount)
                    }
                    map[type] = data
                } else {
                    hasUnreadable = true
                }
            }
            if !map.isEmpty {
                snapshots.append(PasteboardItemSnapshot(dataByType: map))
            } else if !item.types.isEmpty {
                hasUnreadable = true
            }
        }

        // If another app mutated the clipboard during snapshot reading, do not restore a stale snapshot
        let unchangedDuringRead = (pasteboard.changeCount == startChangeCount)
        return ClipboardSnapshot(
            items: snapshots,
            isValidForRestore: !hasUnreadable && unchangedDuringRead,
            changeCountAtSnapshot: startChangeCount
        )
    }

    @discardableResult
    private func restorePasteboard(_ pasteboard: NSPasteboard, snapshot: ClipboardSnapshot) -> Bool {
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return true }

        var allDataSet = true
        let restoredItems: [NSPasteboardItem] = snapshot.items.map { itemSnapshot in
            let item = NSPasteboardItem()
            for (type, data) in itemSnapshot.dataByType {
                if !item.setData(data, forType: type) {
                    allDataSet = false
                }
            }
            return item
        }
        let written = pasteboard.writeObjects(restoredItems)
        return allDataSet && written
    }
}
