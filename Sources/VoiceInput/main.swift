import AppKit
import Darwin
import Foundation
import VoiceInputCore

/// Exclusive single-instance lock (I3-KEY-P3-03) preventing duplicate CGEventTaps & double-paste.
private func acquireSingleInstanceLock() -> Int32? {
    let lockURL = AppLogger.appSupportDirectory().appendingPathComponent(".instance.lock", isDirectory: false)
    let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
    guard fd >= 0 else { return nil }
    if flock(fd, LOCK_EX | LOCK_NB) != 0 {
        close(fd)
        return nil
    }
    return fd
}

MainActor.assumeIsolated {
    guard let lockFD = acquireSingleInstanceLock() else {
        // Activate any already-running instance and exit cleanly.
        if let bundleID = Bundle.main.bundleIdentifier {
            let currentPID = ProcessInfo.processInfo.processIdentifier
            let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .first(where: { $0.processIdentifier != currentPID })
            existing?.activate(options: [.activateAllWindows])
        }
        exit(0)
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
    close(lockFD)
}
