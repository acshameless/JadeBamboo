import Carbon
import CoreGraphics
import Foundation

/// Persisted definition for a user-recorded custom Push-to-Talk key (supports both modifier keys
/// like Left Option / Right Shift and regular/function keys like F5, F13, Backtick, etc.).
public struct CustomHotkeyConfig: Codable, Equatable, Sendable {
    public let keyCode: Int64
    public let isModifier: Bool
    public let modifierFlagRaw: UInt64
    public let label: String

    public init(keyCode: Int64, isModifier: Bool, modifierFlagRaw: UInt64 = 0, label: String) {
        self.keyCode = keyCode
        self.isModifier = isModifier
        self.modifierFlagRaw = modifierFlagRaw
        self.label = label
    }

    public var modifierFlag: CGEventFlags {
        CGEventFlags(rawValue: modifierFlagRaw)
    }

    /// Keys that would break system typing or conflict with macOS system presets / Voice's own Tab & Esc shortcuts.
    public static func isDangerousCustomKey(_ keyCode: Int64) -> Bool {
        let code = Int(keyCode)
        let forbidden: Set<Int> = [
            kVK_Escape, kVK_Space, kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab,
            kVK_Delete, kVK_ForwardDelete, kVK_CapsLock,
            kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
            // macOS default system function keys (brightness / Mission Control / Launchpad / volume)
            kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F11, kVK_F12,
            // Bare alphanumeric typing keys
            kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F,
            kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L,
            kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
            kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X,
            kVK_ANSI_Y, kVK_ANSI_Z,
            kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
            kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9
        ]
        return forbidden.contains(code)
    }

    /// Returns a built-in `PushToTalkKey` preset if `keyCode` matches one directly.
    public static func matchingPreset(for keyCode: Int64) -> PushToTalkKey? {
        switch Int(keyCode) {
        case kVK_Function: return .fn
        case kVK_RightOption: return .rightOption
        case kVK_RightCommand: return .rightCommand
        case kVK_RightControl: return .rightControl
        case kVK_Control: return .leftControl
        default: return nil
        }
    }

    /// Returns a localized conflict key name if the pressed key conflicts with macOS system shortcuts.
    public static func systemPresetConflictKey(for keyCode: Int64, hasOtherModifiers: Bool) -> String? {
        if hasOtherModifiers {
            return "status_hotkey_sys_conflict"
        }
        let code = Int(keyCode)
        if code == kVK_CapsLock {
            return "status_hotkey_capslock_conflict"
        }
        if [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F11, kVK_F12].contains(code) {
            return "status_hotkey_fn_sys_conflict"
        }
        if isDangerousCustomKey(keyCode) {
            return "status_hotkey_rejected"
        }
        return nil
    }

    /// Maps common macOS virtual key codes to concise human-readable keycap labels.
    public static func keyLabel(for keyCode: Int64, characters: String? = nil) -> String {
        switch Int(keyCode) {
        case kVK_Function: return "Fn"
        case kVK_Option: return "Left ⌥"
        case kVK_RightOption: return "Right ⌥"
        case kVK_Command: return "Left ⌘"
        case kVK_RightCommand: return "Right ⌘"
        case kVK_Control: return "Left ⌃"
        case kVK_RightControl: return "Right ⌃"
        case kVK_Shift: return "Left ⇧"
        case kVK_RightShift: return "Right ⇧"
        case kVK_CapsLock: return "CapsLock"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_F13: return "F13"
        case kVK_F14: return "F14"
        case kVK_F15: return "F15"
        case kVK_F16: return "F16"
        case kVK_F17: return "F17"
        case kVK_F18: return "F18"
        case kVK_F19: return "F19"
        case kVK_F20: return "F20"
        case kVK_Space: return "Space"
        case kVK_Tab: return "Tab"
        case kVK_ANSI_Grave: return "`"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        default:
            if let ch = characters?.trimmingCharacters(in: .whitespacesAndNewlines), !ch.isEmpty {
                return ch.uppercased()
            }
            return "Key \(keyCode)"
        }
    }

    public static func modifierFlag(for keyCode: Int64) -> CGEventFlags? {
        switch Int(keyCode) {
        case kVK_Function: return .maskSecondaryFn
        case kVK_Option, kVK_RightOption: return .maskAlternate
        case kVK_Command, kVK_RightCommand: return .maskCommand
        case kVK_Control, kVK_RightControl: return .maskControl
        case kVK_Shift, kVK_RightShift: return .maskShift
        case kVK_CapsLock: return .maskAlphaShift
        default: return nil
        }
    }

    /// Device-dependent side-specific modifier mask to distinguish Left vs Right Option/Command/Control/Shift (I3-KEY-P3-01).
    public static func deviceModifierMask(for keyCode: Int64) -> UInt64? {
        switch Int(keyCode) {
        case kVK_Control: return 0x0000_0001       // NX_DEVICELCTLKEYMASK
        case kVK_Shift: return 0x0000_0002         // NX_DEVICELSHIFTKEYMASK
        case kVK_RightShift: return 0x0000_0004    // NX_DEVICERSHIFTKEYMASK
        case kVK_Command: return 0x0000_0008       // NX_DEVICELCMDKEYMASK
        case kVK_RightCommand: return 0x0000_0010  // NX_DEVICERCMDKEYMASK
        case kVK_Option: return 0x0000_0020        // NX_DEVICELALTKEYMASK
        case kVK_RightOption: return 0x0000_0040   // NX_DEVICERALTKEYMASK
        case kVK_RightControl: return 0x0000_2000  // NX_DEVICERCTLKEYMASK
        default: return nil
        }
    }
}

public enum PushToTalkKey: String, CaseIterable, Codable, Sendable {
    case fn = "fn"
    case rightOption = "rightOption"
    case rightCommand = "rightCommand"
    case rightControl = "rightControl"
    case leftControl = "leftControl"
    case custom = "custom"

    public static let defaultKey: PushToTalkKey = .fn
    public static let presets: [PushToTalkKey] = [.fn, .rightOption, .rightCommand, .rightControl, .leftControl]

    public var keyCode: Int64 {
        switch self {
        case .fn: return Int64(kVK_Function)
        case .rightOption: return Int64(kVK_RightOption)
        case .rightCommand: return Int64(kVK_RightCommand)
        case .rightControl: return Int64(kVK_RightControl)
        case .leftControl: return Int64(kVK_Control)
        case .custom: return AppSettings.shared.customHotkey?.keyCode ?? Int64(kVK_F5)
        }
    }

    public var modifierFlag: CGEventFlags {
        switch self {
        case .fn: return .maskSecondaryFn
        case .rightOption: return .maskAlternate
        case .rightCommand: return .maskCommand
        case .rightControl, .leftControl: return .maskControl
        case .custom: return AppSettings.shared.customHotkey?.modifierFlag ?? []
        }
    }

    /// Other modifier flags that indicate a key combination rather than solo push-to-talk.
    public var otherModifiersMask: CGEventFlags {
        let all: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn]
        return all.subtracting(modifierFlag)
    }

    /// Suppress Fn press/release (including custom-recorded Fn) to prevent macOS Emoji & Symbols picker (I3-KEY-P2-02).
    public var shouldSuppressFlagsChanged: Bool {
        self == .fn || keyCode == Int64(kVK_Function)
    }

    public var displayName: String {
        switch self {
        case .fn: return "Fn (Globe)"
        case .rightOption: return "Right Option (⌥)"
        case .rightCommand: return "Right Command (⌘)"
        case .rightControl: return "Right Control (⌃)"
        case .leftControl: return "Left Control (⌃)"
        case .custom:
            if let cfg = AppSettings.shared.customHotkey {
                return "Custom (\(cfg.label))"
            }
            return "Custom"
        }
    }

    public var shortLabel: String {
        switch self {
        case .fn: return "Fn"
        case .rightOption: return "Right ⌥"
        case .rightCommand: return "Right ⌘"
        case .rightControl: return "Right ⌃"
        case .leftControl: return "Left ⌃"
        case .custom: return AppSettings.shared.customHotkey?.label ?? "Custom"
        }
    }
}
