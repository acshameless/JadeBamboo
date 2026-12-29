import AppKit
import Foundation

/// Per-application context profile engine that adapts Auto-Enter safety and formatting
/// to the currently focused macOS application (Terminal/IDE vs Chat/IM vs Docs/Mail).
public enum AppProfileCategory: String, Equatable, Sendable {
    case terminalOrIDE = "Terminal / IDE"
    case chatOrIM = "Chat / IM"
    case documentOrMail = "Docs / Mail"
    case general = "General"
}

public enum AppProfileRuleEngine {
    private static let terminalAndIDEExactIDs: Set<String> = [
        "com.apple.terminal",
        "com.googlecode.iterm2",
        "dev.warp.warp-stable",
        "dev.warp.warp-preview",
        "com.mitchellh.ghostty",
        "io.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "co.zeit.hyper",
        "com.microsoft.vscode",
        "com.microsoft.vscodeinsiders",
        "com.vscodium",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.exafunction.windsurf",
        "dev.zed.zed",
        "com.sublimetext.4",
        "com.panic.nova",
        "com.apple.dt.xcode"
    ]

    private static let terminalAndIDEDotPrefixes: [String] = [
        "com.jetbrains."
    ]

    private static let chatAndIMExactIDs: Set<String> = [
        "com.tencent.xinwechat",
        "com.tinyspeck.slackmacgap",
        "com.electron.lark",
        "com.bytedance.feishu",
        "ru.keepcoder.telegram",
        "com.hnc.discord",
        "com.apple.mobilesms",
        "com.alibaba.dingtalkmac",
        "com.tencent.qq",
        "org.whispersystems.signal-desktop",
        "net.whatsapp.whatsapp"
    ]

    private static let docAndMailExactIDs: Set<String> = [
        "notion.id",
        "md.obsidian",
        "com.apple.mail",
        "com.apple.notes",
        "com.apple.iwork.pages",
        "com.microsoft.word",
        "com.microsoft.outlook",
        "com.readdle.smartemail-mac",
        "com.linear"
    ]

    /// Password managers & credential vaults where dictation & auto-copy must be strictly blocked.
    private static let credentialExactIDs: Set<String> = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.agilebits.onepassword4",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
        "com.apple.keychainaccess",
        "com.apple.passwords",
        "com.dashlane.dashlanephonefinal",
        "com.lastpass.lastpassmacdesktop",
        "com.enpass.enpass-desktop",
        "com.protonpass.mac"
    ]

    private static let credentialDotPrefixes: [String] = [
        "com.1password.",
        "com.agilebits.onepassword",
        "com.bitwarden.",
        "org.keepassxc."
    ]

    public static func classify(bundleID: String?) -> AppProfileCategory {
        guard let raw = bundleID, !raw.isEmpty else { return .general }
        let id = raw.lowercased()
        if terminalAndIDEExactIDs.contains(id) || terminalAndIDEDotPrefixes.contains(where: { id.hasPrefix($0) }) {
            return .terminalOrIDE
        }
        if chatAndIMExactIDs.contains(id) {
            return .chatOrIM
        }
        if docAndMailExactIDs.contains(id) {
            return .documentOrMail
        }
        return .general
    }

    public static func isCredentialManager(bundleID: String?) -> Bool {
        guard let raw = bundleID, !raw.isEmpty else { return false }
        let id = raw.lowercased()
        return credentialExactIDs.contains(id) || credentialDotPrefixes.contains(where: { id.hasPrefix($0) })
    }

    @MainActor
    public static func appInfo(forPID pid: pid_t?) -> (name: String?, bundleID: String?, category: AppProfileCategory) {
        guard let pid = pid, let app = NSRunningApplication(processIdentifier: pid) else {
            return (nil, nil, .general)
        }
        let bundleID = app.bundleIdentifier
        return (app.localizedName, bundleID, classify(bundleID: bundleID))
    }

    /// Determines whether Auto-Enter should fire for the target app.
    /// When `smartProfilesEnabled` is `true`, Terminals/IDEs and Docs/Mail suppress accidental Enter sends,
    /// while Chat/IM and general apps (browsers, AI chats, search bars) auto-press Enter.
    public static func shouldAutoPressEnter(
        globalAutoEnter: Bool,
        smartProfilesEnabled: Bool,
        category: AppProfileCategory
    ) -> Bool {
        guard globalAutoEnter else { return false }
        guard smartProfilesEnabled else { return true }
        switch category {
        case .chatOrIM, .general:
            return true
        case .terminalOrIDE, .documentOrMail:
            return false
        }
    }
}
