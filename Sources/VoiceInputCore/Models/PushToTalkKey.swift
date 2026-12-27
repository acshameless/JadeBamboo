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

    /// Suppress Fn press/release to prevent macOS Emoji & Symbols picker.
    public var shouldSuppressFlagsChanged: Bool {
        self == .fn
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
