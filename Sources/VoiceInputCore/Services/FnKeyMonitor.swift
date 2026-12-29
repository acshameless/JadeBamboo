import ApplicationServices
import Carbon
import Foundation

/// Pure state machine for push-to-talk hotkey detection (Fn or configurable modifier key),
/// combo cancellation (including CapsLock), synthetic-event filtering, and tap-disable recovery.
public struct FnKeyStateMachine {
    public enum Action: Equatable {
        case none(suppressEvent: Bool)
        case fnDown(suppressEvent: Bool)
        case fnToggleLocked(suppressEvent: Bool)
        case fnUp(suppressEvent: Bool)
        case fnCancel(suppressEvent: Bool)
    }

    public private(set) var hotkey: PushToTalkKey
    public private(set) var customHotkey: CustomHotkeyConfig?
    public private(set) var isFnDown = false
    public private(set) var isToggleLocked = false
    public private(set) var fnComboTriggered = false
    private var suppressedRegularKeyDown = false
    private var capsLockActiveAtFnDown = false
    private var lastTapDownTime: TimeInterval = 0
    private var lastTapUpTime: TimeInterval = 0
    private static let doubleTapWindow: TimeInterval = 0.32
    private static let maxShortTapDuration: TimeInterval = 0.25

    public init(hotkey: PushToTalkKey = .defaultKey, customHotkey: CustomHotkeyConfig? = nil) {
        self.hotkey = hotkey
        self.customHotkey = customHotkey
    }

    private var isRegularKeyMode: Bool {
        hotkey == .custom && (customHotkey?.isModifier == false)
    }

    private var effectiveKeyCode: Int64 {
        if hotkey == .custom, let cfg = customHotkey {
            return cfg.keyCode
        }
        return hotkey.keyCode
    }

    public mutating func setHotkey(_ newHotkey: PushToTalkKey, customHotkey: CustomHotkeyConfig? = nil) -> Action {
        hotkey = newHotkey
        self.customHotkey = customHotkey
        suppressedRegularKeyDown = false
        if isFnDown || isToggleLocked {
            isFnDown = false
            isToggleLocked = false
            fnComboTriggered = false
            return .fnCancel(suppressEvent: false)
        }
        return .none(suppressEvent: false)
    }

    public mutating func handleTapDisabled() -> Action {
        suppressedRegularKeyDown = false
        guard isFnDown || isToggleLocked else { return .none(suppressEvent: false) }
        isFnDown = false
        isToggleLocked = false
        fnComboTriggered = false
        return .fnCancel(suppressEvent: false)
    }

    public mutating func unlockToggleIfNeeded() {
        isToggleLocked = false
        isFnDown = false
        fnComboTriggered = false
        suppressedRegularKeyDown = false
    }

    /// Handles a keyDown event. Supports custom non-modifier Push-to-Talk keys (e.g. F5, F13, Backtick)
    /// while ignoring synthetic events (our own Cmd+V/Cmd+C) and cancelling modifier combos on hardware keys.
    public mutating func handleKeyDown(
        keyCode: Int64 = -1,
        isAutoRepeat: Bool = false,
        hasModifiers: Bool = false,
        isSynthetic: Bool = false,
        timestamp: TimeInterval? = nil
    ) -> Action {
        guard !isSynthetic else { return .none(suppressEvent: false) }

        if isRegularKeyMode && keyCode == effectiveKeyCode {
            guard !hasModifiers else {
                suppressedRegularKeyDown = false
                return .none(suppressEvent: false)
            }
            if isAutoRepeat { return .none(suppressEvent: suppressedRegularKeyDown) }

            suppressedRegularKeyDown = true
            if isToggleLocked {
                isToggleLocked = false
                isFnDown = false
                fnComboTriggered = false
                lastTapUpTime = 0
                return .fnUp(suppressEvent: true)
            }
            if !isFnDown {
                isFnDown = true
                fnComboTriggered = false
                if let now = timestamp, lastTapUpTime > 0, (now - lastTapUpTime) <= Self.doubleTapWindow {
                    isToggleLocked = true
                    lastTapUpTime = 0
                    lastTapDownTime = 0
                    return .fnToggleLocked(suppressEvent: true)
                }
                lastTapDownTime = timestamp ?? 0
                return .fnDown(suppressEvent: true)
            }
            return .none(suppressEvent: true)
        }

        if isFnDown && !fnComboTriggered && !isRegularKeyMode {
            fnComboTriggered = true
            return .fnCancel(suppressEvent: false)
        }
        return .none(suppressEvent: false)
    }

    public mutating func handleKeyUp(
        keyCode: Int64,
        isSynthetic: Bool = false,
        timestamp: TimeInterval? = nil
    ) -> Action {
        guard !isSynthetic, isRegularKeyMode, keyCode == effectiveKeyCode else {
            return .none(suppressEvent: false)
        }
        // Only suppress keyUp if we actually suppressed its matching keyDown (so Cmd+F5 never loses keyUp)
        let shouldSuppress = suppressedRegularKeyDown
        suppressedRegularKeyDown = false
        guard shouldSuppress else { return .none(suppressEvent: false) }
        if isToggleLocked {
            isFnDown = false
            return .none(suppressEvent: true)
        }
        guard isFnDown else { return .none(suppressEvent: true) }
        isFnDown = false
        fnComboTriggered = false
        if let now = timestamp, lastTapDownTime > 0, (now - lastTapDownTime) <= Self.maxShortTapDuration {
            lastTapUpTime = now
        } else {
            lastTapUpTime = 0
        }
        return .fnUp(suppressEvent: true)
    }

    public mutating func handleFlagsChanged(
        keyCode: Int64,
        fnFlagPresent: Bool,
        hasOtherModifiers: Bool,
        capsLockActive: Bool = false,
        timestamp: TimeInterval? = nil
    ) -> Action {
        if isRegularKeyMode {
            return .none(suppressEvent: false)
        }
        let isTargetKey = (keyCode == effectiveKeyCode)
        let isCapsLockKey = (keyCode == Int64(kVK_CapsLock))
        let suppress = (hotkey == .custom)
            ? (effectiveKeyCode == Int64(kVK_Function))
            : hotkey.shouldSuppressFlagsChanged

        if isTargetKey {
            if fnFlagPresent && !hasOtherModifiers {
                if isToggleLocked {
                    // Second press while hands-free locked -> finish and stop dictation
                    isToggleLocked = false
                    isFnDown = false
                    fnComboTriggered = false
                    lastTapUpTime = 0
                    return .fnUp(suppressEvent: suppress)
                }
                if !isFnDown {
                    isFnDown = true
                    fnComboTriggered = false
                    capsLockActiveAtFnDown = capsLockActive
                    if let now = timestamp, lastTapUpTime > 0, (now - lastTapUpTime) <= Self.doubleTapWindow {
                        // Quick double-tap enters Hands-Free Toggle Lock mode!
                        isToggleLocked = true
                        lastTapUpTime = 0
                        lastTapDownTime = 0
                        return .fnToggleLocked(suppressEvent: suppress)
                    }
                    lastTapDownTime = timestamp ?? 0
                    return .fnDown(suppressEvent: suppress)
                }
                return .none(suppressEvent: suppress)
            } else if !fnFlagPresent && isFnDown {
                let wasCombo = fnComboTriggered
                isFnDown = false
                fnComboTriggered = false
                if isToggleLocked {
                    // Release after entering toggle-lock stays recording hands-free
                    return .none(suppressEvent: suppress)
                }
                // Only record a short tap (< 250ms) as eligible for double-tap hands-free lock
                // so normal back-to-back dictations never accidentally trigger Toggle Lock.
                if !wasCombo, let now = timestamp, lastTapDownTime > 0, (now - lastTapDownTime) <= Self.maxShortTapDuration {
                    lastTapUpTime = now
                } else {
                    lastTapUpTime = 0
                }
                return wasCombo ? .none(suppressEvent: suppress) : .fnUp(suppressEvent: suppress)
            } else if isFnDown {
                if hasOtherModifiers && !fnComboTriggered {
                    fnComboTriggered = true
                    isToggleLocked = false
                    return .fnCancel(suppressEvent: suppress)
                }
                return .none(suppressEvent: suppress)
            }
            return .none(suppressEvent: false)
        }

        // Non-target flagsChanged event (another modifier or CapsLock pressed while hotkey is held)
        if isFnDown {
            if !fnFlagPresent {
                let wasCombo = fnComboTriggered
                isFnDown = false
                fnComboTriggered = false
                return wasCombo ? .none(suppressEvent: false) : .fnUp(suppressEvent: false)
            }
            let capsLockToggled = isCapsLockKey || (capsLockActive != capsLockActiveAtFnDown)
            if (hasOtherModifiers || capsLockToggled) && !fnComboTriggered {
                fnComboTriggered = true
                return .fnCancel(suppressEvent: false)
            }
        }

        return .none(suppressEvent: false)
    }
}

public final class FnKeyMonitor {
    public var onFnDown: (() -> Void)?
    public var onFnToggleLocked: (() -> Void)?
    public var onFnUp: (() -> Void)?
    public var onFnCancel: (() -> Void)?
    public var onEscapePressed: (() -> Void)?
    public var onTabPressed: (() -> Void)?
    public var onTapStatusChanged: ((Bool) -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var stateMachine: FnKeyStateMachine
    private var sideMaskObservedOnDown = false

    public var isRunning: Bool {
        eventTap != nil
    }

    public var isTapActive: Bool {
        guard let tap = eventTap else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    public init(hotkey: PushToTalkKey = .defaultKey) {
        self.stateMachine = FnKeyStateMachine(hotkey: hotkey)
    }

    deinit {
        stop()
    }

    public func setHotkey(_ hotkey: PushToTalkKey, customHotkey: CustomHotkeyConfig? = AppSettings.shared.customHotkey) {
        sideMaskObservedOnDown = false
        let action = stateMachine.setHotkey(hotkey, customHotkey: customHotkey)
        if case .fnCancel = action {
            DispatchQueue.main.async { [weak self] in
                self?.onFnCancel?()
            }
        }
    }

    public static func isAccessibilityGranted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    public func start() -> Bool {
        if let tap = eventTap {
            if CGEvent.tapIsEnabled(tap: tap) {
                return true
            }
            CGEvent.tapEnable(tap: tap, enable: true)
            if CGEvent.tapIsEnabled(tap: tap) {
                return true
            }
            stop()
        }

        let eventMask = (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon = refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let monitor = Unmanaged<FnKeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
                return monitor.handleEvent(type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            notifyTapStatus(false)
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            notifyTapStatus(false)
            return false
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        guard CGEvent.tapIsEnabled(tap: tap) else {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFMachPortInvalidate(tap)
            notifyTapStatus(false)
            return false
        }

        self.eventTap = tap
        self.runLoopSource = source
        notifyTapStatus(true)
        return true
    }

    public static var isSecureInputActive: Bool {
        IsSecureEventInputEnabled()
    }

    /// Resets held/toggle-locked hotkey state on system sleep, screen lock, or fast-user-switch.
    public func resetState() {
        sideMaskObservedOnDown = false
        let action = stateMachine.handleTapDisabled()
        if case .fnCancel = action {
            DispatchQueue.main.async { [weak self] in
                self?.onFnCancel?()
            }
        }
    }

    public func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        sideMaskObservedOnDown = false
        // Preserve customHotkey across tap restart/recovery (fixes JD4-006)
        stateMachine = FnKeyStateMachine(hotkey: stateMachine.hotkey, customHotkey: stateMachine.customHotkey)
    }

    /// Resolves whether the target modifier key is pressed for a `flagsChanged` event across ALL macOS keyboards.
    /// Critically, macOS sets `NX_NONCOALESCEDMASK` (`0x0100`) in the low 16 bits of `CGEventFlags` even when
    /// external/Bluetooth keyboards omit `NX_DEVICERCTLKEYMASK` (`0x2000`) or side-specific bits. Checking
    /// `(flags.rawValue & 0xFFFF) != 0` falsely rejected every `Right ^` / `Right ⌥` press on such keyboards.
    public static func resolveModifierFlagPresent(
        keyCode: Int64,
        effectiveKeyCode: Int64,
        flags: CGEventFlags,
        targetModFlag: CGEventFlags,
        isCurrentlyDown: Bool,
        sideMaskObservedOnDown: inout Bool
    ) -> Bool {
        guard !targetModFlag.isEmpty, flags.contains(targetModFlag) else {
            sideMaskObservedOnDown = false
            return false
        }
        let sideMask = CustomHotkeyConfig.deviceModifierMask(for: effectiveKeyCode)
        if keyCode == effectiveKeyCode {
            if !isCurrentlyDown {
                // Hardware key itself fired flagsChanged while modifier flag is active -> ALWAYS a press.
                sideMaskObservedOnDown = (sideMask != nil) && ((flags.rawValue & sideMask!) != 0)
                return true
            }
            if sideMaskObservedOnDown, let sm = sideMask {
                let stillDown = (flags.rawValue & sm) != 0
                if !stillDown { sideMaskObservedOnDown = false }
                return stillDown
            }
            // Same physical key fired flagsChanged again while already down & modifier still set
            // (opposite-side modifier is held) -> this physical key was released.
            return false
        }
        // Non-target modifier fired flagsChanged while targetModFlag remains set
        if sideMaskObservedOnDown, let sm = sideMask {
            return (flags.rawValue & sm) != 0
        }
        return true
    }

    private func notifyTapStatus(_ active: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.onTapStatusChanged?(active)
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let action = stateMachine.handleTapDisabled()
            if case .fnCancel = action {
                DispatchQueue.main.async { [weak self] in
                    self?.onFnCancel?()
                }
            }
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
                if !CGEvent.tapIsEnabled(tap: tap) {
                    notifyTapStatus(false)
                }
            } else {
                notifyTapStatus(false)
            }
            return Unmanaged.passUnretained(event)
        }

        let ownPID = Int64(ProcessInfo.processInfo.processIdentifier)
        let action: FnKeyStateMachine.Action
        switch type {
        case .keyDown:
            let userData = event.getIntegerValueField(.eventSourceUserData)
            let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
            // Ignore ONLY our own synthetic events (tagged or posted by own PID) so legitimate key remappers
            // like Karabiner-Elements / BetterTouchTool continue to work seamlessly.
            let isSynthetic = (userData == VoiceInputEventMarker.syntheticEventTag) || (sourcePID == ownPID)
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if !isSynthetic && keyCode == Int64(kVK_Escape) && (stateMachine.isFnDown || stateMachine.isToggleLocked) {
                stateMachine.unlockToggleIfNeeded()
                DispatchQueue.main.async { [weak self] in
                    self?.onEscapePressed?()
                }
                return nil
            }
            let isAutoRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            // Feature #5 (Option C): Pressing Tab while recording toggles Voice Command Mode
            // without cancelling recording or typing a tab into the target app.
            // Ignore macOS key auto-repeat so holding Tab never strobes/flickers the HUD capsule.
            if !isSynthetic && keyCode == Int64(kVK_Tab) && (stateMachine.isFnDown || stateMachine.isToggleLocked) {
                if !isAutoRepeat {
                    DispatchQueue.main.async { [weak self] in
                        self?.onTabPressed?()
                    }
                }
                return nil
            }
            let modMask: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
            let hasMods = !event.flags.intersection(modMask).isEmpty
            action = stateMachine.handleKeyDown(
                keyCode: keyCode,
                isAutoRepeat: isAutoRepeat,
                hasModifiers: hasMods,
                isSynthetic: isSynthetic,
                timestamp: CFAbsoluteTimeGetCurrent()
            )
        case .keyUp:
            let userData = event.getIntegerValueField(.eventSourceUserData)
            let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
            let isSynthetic = (userData == VoiceInputEventMarker.syntheticEventTag) || (sourcePID == ownPID)
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            action = stateMachine.handleKeyUp(
                keyCode: keyCode,
                isSynthetic: isSynthetic,
                timestamp: CFAbsoluteTimeGetCurrent()
            )
        case .flagsChanged:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            let targetKey = stateMachine.hotkey
            let effectiveKeyCode = (targetKey == .custom)
                ? (stateMachine.customHotkey?.keyCode ?? targetKey.keyCode)
                : targetKey.keyCode
            let targetModFlag = (targetKey == .custom)
                ? (stateMachine.customHotkey?.modifierFlag ?? [])
                : targetKey.modifierFlag
            let allMods: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn]
            let otherModsMask = allMods.subtracting(targetModFlag)
            let targetFlagPresent = Self.resolveModifierFlagPresent(
                keyCode: keyCode,
                effectiveKeyCode: effectiveKeyCode,
                flags: flags,
                targetModFlag: targetModFlag,
                isCurrentlyDown: stateMachine.isFnDown,
                sideMaskObservedOnDown: &sideMaskObservedOnDown
            )
            let hasOtherModifiers = !flags.intersection(otherModsMask).isEmpty
            let capsLockActive = flags.contains(.maskAlphaShift)
            action = stateMachine.handleFlagsChanged(
                keyCode: keyCode,
                fnFlagPresent: targetFlagPresent,
                hasOtherModifiers: hasOtherModifiers,
                capsLockActive: capsLockActive,
                timestamp: CFAbsoluteTimeGetCurrent()
            )
        default:
            return Unmanaged.passUnretained(event)
        }

        switch action {
        case .none(let suppress):
            return suppress ? nil : Unmanaged.passUnretained(event)
        case .fnDown(let suppress):
            DispatchQueue.main.async { [weak self] in
                self?.onFnDown?()
            }
            return suppress ? nil : Unmanaged.passUnretained(event)
        case .fnToggleLocked(let suppress):
            DispatchQueue.main.async { [weak self] in
                self?.onFnToggleLocked?()
            }
            return suppress ? nil : Unmanaged.passUnretained(event)
        case .fnUp(let suppress):
            DispatchQueue.main.async { [weak self] in
                self?.onFnUp?()
            }
            return suppress ? nil : Unmanaged.passUnretained(event)
        case .fnCancel(let suppress):
            DispatchQueue.main.async { [weak self] in
                self?.onFnCancel?()
            }
            return suppress ? nil : Unmanaged.passUnretained(event)
        }
    }
}
