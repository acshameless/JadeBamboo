import AppKit
import QuartzCore

/// Three-section Venetian Emerald & Antique Gold Xianxia floating HUD capsule:
/// [ Left: Localized skill badge (传音法阵 / 凝声成字 / 神识润色 / 灵识改写 / 落字成章) ]
/// [ Center: 5-bar real-time golden bamboo waveform ]
/// [ Right: Crisp monospaced live timer (00:01.4) or concise commit telemetry ]
@MainActor
public final class FloatingHUDPanel: HUDPresenting {
    private static let panelHeight: CGFloat = 56
    private static let cornerRadius: CGFloat = 28
    private static let baseLeftWidth: CGFloat = 128
    private static let centerSectionWidth: CGFloat = 108
    private static let baseRightWidth: CGFloat = 120
    private static let maxLeftWidth: CGFloat = 176
    private static let maxRightWidth: CGFloat = 264
    private static let badgeHeight: CGFloat = 32
    private static let statusDotSize: CGFloat = 10
    private static let dividerWidth: CGFloat = 1
    private static let bottomMargin: CGFloat = 76
    private static let badgeFont = NSFont.systemFont(ofSize: 14.5, weight: .semibold)
    private static let timerFont = NSFont.monospacedDigitSystemFont(ofSize: 15.0, weight: .semibold)
    private static let statusTextFont = NSFont.systemFont(ofSize: 14.0, weight: .medium)

    private static let entryDuration: TimeInterval = AtelierTheme.Motion.panelEntry
    private static let resizeDuration: TimeInterval = AtelierTheme.Motion.standard
    private static let exitDuration: TimeInterval = AtelierTheme.Motion.panelExit

    private let panel: NSPanel
    private let effectView: NSVisualEffectView
    private let emeraldTintView: NSView
    private let emeraldGradient: CAGradientLayer
    private let statusBadgeView: NSView
    private let statusDotView: NSView
    private let statusBadgeLabel: NSTextField
    private let leftDividerView: NSView
    private let waveformView: WaveformView
    private let rightDividerView: NSView
    private let textLabel: NSTextField

    private enum DisplayState {
        case hidden
        case showing
        case hiding
    }

    private var currentLeftWidth: CGFloat = FloatingHUDPanel.baseLeftWidth
    private var currentRightWidth: CGFloat = FloatingHUDPanel.baseRightWidth
    private var lockedVisibleFrame: NSRect?
    private var displayState: DisplayState = .hidden
    private var hideGeneration = 0
    private var pendingHideCompletions: [() -> Void] = []
    private var noticeDismissTask: Task<Void, Never>?
    private var liveTimerTask: Task<Void, Never>?
    private var phaseStartTime: CFAbsoluteTime = 0
    private var commandSelectedCharCount: Int? = nil
    private var screenObserver: NSObjectProtocol?
    private var a11yObserver: NSObjectProtocol?

    public init() {
        let initialWidth = Self.totalWidth(leftWidth: Self.baseLeftWidth, rightWidth: Self.baseRightWidth)
        let initialRect = NSRect(x: 0, y: 0, width: initialWidth, height: Self.panelHeight)

        let panel = NSPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true

        let effectView = NSVisualEffectView(frame: initialRect)
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.autoresizingMask = [.width, .height]
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = Self.cornerRadius
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 1.25
        effectView.layer?.borderColor = AtelierTheme.goldBright.withAlphaComponent(0.78).cgColor

        // Venetian Emerald Jade lacquer backdrop
        let emeraldTintView = NSView(frame: initialRect)
        emeraldTintView.autoresizingMask = [.width, .height]
        emeraldTintView.wantsLayer = true
        let emeraldGradient = CAGradientLayer()
        emeraldGradient.colors = [
            NSColor(srgbRed: 17/255, green: 68/255, blue: 58/255, alpha: 0.95).cgColor,
            AtelierTheme.emeraldDeep.withAlphaComponent(0.97).cgColor
        ]
        emeraldGradient.startPoint = CGPoint(x: 0.5, y: 1.0)
        emeraldGradient.endPoint = CGPoint(x: 0.5, y: 0.0)
        emeraldGradient.frame = initialRect
        emeraldTintView.layer?.addSublayer(emeraldGradient)

        // Section 1 (Left): Clean borderless Xianxia skill label + prominent pulsing status dot
        let statusBadgeView = NSView(frame: NSRect(
            x: 14,
            y: (Self.panelHeight - Self.badgeHeight) / 2.0,
            width: Self.baseLeftWidth - 26,
            height: Self.badgeHeight
        ))
        statusBadgeView.wantsLayer = true
        statusBadgeView.layer?.backgroundColor = NSColor.clear.cgColor

        let statusDotView = NSView(frame: NSRect(
            x: 4,
            y: (Self.badgeHeight - Self.statusDotSize) / 2.0,
            width: Self.statusDotSize,
            height: Self.statusDotSize
        ))
        statusDotView.wantsLayer = true
        statusDotView.layer?.cornerRadius = Self.statusDotSize / 2.0
        statusDotView.layer?.backgroundColor = AtelierTheme.statusRed.cgColor
        statusDotView.layer?.shadowColor = AtelierTheme.statusRed.cgColor
        statusDotView.layer?.shadowOpacity = 0.95
        statusDotView.layer?.shadowRadius = 6.0
        statusDotView.layer?.shadowOffset = .zero

        let statusBadgeLabel = NSTextField(labelWithString: L10n.t("hud_badge_listen"))
        statusBadgeLabel.font = Self.badgeFont
        statusBadgeLabel.textColor = AtelierTheme.goldBright
        statusBadgeLabel.alignment = .left
        statusBadgeLabel.lineBreakMode = .byTruncatingTail
        statusBadgeLabel.maximumNumberOfLines = 1
        statusBadgeLabel.usesSingleLineMode = true
        statusBadgeLabel.backgroundColor = .clear
        statusBadgeLabel.isBezeled = false
        statusBadgeLabel.isEditable = false
        statusBadgeLabel.isSelectable = false
        statusBadgeLabel.frame = NSRect(x: 22, y: (Self.badgeHeight - 20) / 2.0, width: Self.baseLeftWidth - 48, height: 20)

        statusBadgeView.addSubview(statusDotView)
        statusBadgeView.addSubview(statusBadgeLabel)

        let leftDividerView = NSView(frame: NSRect(
            x: Self.baseLeftWidth,
            y: 14,
            width: Self.dividerWidth,
            height: Self.panelHeight - 28
        ))
        leftDividerView.wantsLayer = true
        leftDividerView.layer?.backgroundColor = AtelierTheme.gold.withAlphaComponent(0.35).cgColor

        // Section 2 (Center): Five-pillar golden bamboo waveform
        let waveformView = WaveformView(frame: NSRect(
            x: Self.baseLeftWidth + (Self.centerSectionWidth - WaveformView.preferredSize.width) / 2.0,
            y: (Self.panelHeight - WaveformView.preferredSize.height) / 2.0,
            width: WaveformView.preferredSize.width,
            height: WaveformView.preferredSize.height
        ))

        let rightDividerView = NSView(frame: NSRect(
            x: Self.baseLeftWidth + Self.centerSectionWidth,
            y: 14,
            width: Self.dividerWidth,
            height: Self.panelHeight - 28
        ))
        rightDividerView.wantsLayer = true
        rightDividerView.layer?.backgroundColor = AtelierTheme.gold.withAlphaComponent(0.35).cgColor

        // Section 3 (Right): Crisp monospaced timer or concise commit telemetry
        let textLabel = NSTextField(labelWithString: "00:00.0")
        textLabel.font = Self.timerFont
        textLabel.textColor = AtelierTheme.ivory
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.maximumNumberOfLines = 1
        textLabel.usesSingleLineMode = true
        textLabel.alignment = .center
        textLabel.backgroundColor = .clear
        textLabel.isBezeled = false
        textLabel.isEditable = false
        textLabel.isSelectable = false
        textLabel.frame = NSRect(
            x: Self.baseLeftWidth + Self.centerSectionWidth + 10,
            y: (Self.panelHeight - 22) / 2.0,
            width: Self.baseRightWidth - 22,
            height: 22
        )

        effectView.addSubview(emeraldTintView)
        effectView.addSubview(statusBadgeView)
        effectView.addSubview(leftDividerView)
        effectView.addSubview(waveformView)
        effectView.addSubview(rightDividerView)
        effectView.addSubview(textLabel)
        panel.contentView = effectView

        self.panel = panel
        self.effectView = effectView
        self.emeraldTintView = emeraldTintView
        self.emeraldGradient = emeraldGradient
        self.statusBadgeView = statusBadgeView
        self.statusDotView = statusDotView
        self.statusBadgeLabel = statusBadgeLabel
        self.leftDividerView = leftDividerView
        self.waveformView = waveformView
        self.rightDividerView = rightDividerView
        self.textLabel = textLabel

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.lockedVisibleFrame = nil
                if self.displayState == .showing {
                    let frame = self.centeredFrame(leftWidth: self.currentLeftWidth, rightWidth: self.currentRightWidth)
                    self.panel.setFrame(frame, display: true)
                    self.layoutSubviews(width: frame.width)
                }
            }
        }

        a11yObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyAccessibilityMaterialIfNeeded()
            }
        }
    }

    deinit {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = a11yObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    public func setClipping(_ clipping: Bool) {
        waveformView.setClipping(clipping)
    }

    public func showRecording(placeholder: String = "") {
        let isHandsFree = placeholder.contains("🔒") || placeholder == L10n.t("hud_locked")
        showRecording(handsFree: isHandsFree, isCommandMode: false, concurrentCount: 1, targetScreenFrame: nil)
    }

    public func showRecording(handsFree: Bool, isCommandMode: Bool, concurrentCount: Int, targetScreenFrame: NSRect?) {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        liveTimerTask?.cancel()
        liveTimerTask = nil
        hideGeneration += 1
        phaseStartTime = CFAbsoluteTimeGetCurrent()
        commandSelectedCharCount = nil
        lockedVisibleFrame = targetScreenFrame ?? activeScreen()?.visibleFrame

        let badgeTitle = handsFree ? L10n.t("hud_badge_locked") : L10n.t("hud_badge_listen")
        let dotColor = handsFree ? AtelierTheme.goldBright : AtelierTheme.statusRed

        applyAccessibilityMaterialIfNeeded()
        panel.setAccessibilityRole(.popover)
        panel.setAccessibilityLabel(L10n.t("hud_a11y_label"))

        setBadge(title: badgeTitle, dotColor: dotColor, textColor: AtelierTheme.goldBright, pulsing: true)

        textLabel.font = Self.timerFont
        textLabel.textColor = AtelierTheme.ivory
        textLabel.stringValue = concurrentCount > 1 ? "×\(concurrentCount) · 00:00.0" : "00:00.0"

        currentLeftWidth = measuredLeftWidth(for: badgeTitle)
        currentRightWidth = measuredRightWidth(for: textLabel.stringValue)
        let targetFrame = centeredFrame(leftWidth: currentLeftWidth, rightWidth: currentRightWidth)
        panel.setFrame(targetFrame, display: true)
        layoutSubviews(width: targetFrame.width)

        waveformView.startAnimating()
        waveformView.setMode(.recording)
        presentWithSpringAnimation()
        startLiveTimer(mode: .recording)
        announceVoiceOver(badgeTitle)
    }

    public func updateAudioLevel(_ normalizedRMS: Double) {
        waveformView.setAudioLevel(normalizedRMS)
    }

    public func showTranscribing() {
        enterProcessingPhase(
            badgeTitle: L10n.t("hud_badge_transcribe"),
            dotColor: AtelierTheme.goldBright,
            textColor: AtelierTheme.goldBright
        )
    }

    public func updateTranscript(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == L10n.t("hud_transcribing") {
            showTranscribing()
        } else if trimmed == L10n.t("hud_no_selection") || trimmed == L10n.t("hud_listening") {
            commandSelectedCharCount = nil
            setBadge(
                title: L10n.t("hud_badge_listen"),
                dotColor: AtelierTheme.statusRed,
                textColor: AtelierTheme.goldBright,
                pulsing: true
            )
        }
    }

    public func updateStreamingTranscript(stablePrefix: String, partialTail: String) {
        // Intentionally preserve the calm 3-section timer layout during dictation (no subtitle jitter).
    }

    public func showCommandMode(selectedCharCount: Int) {
        commandSelectedCharCount = selectedCharCount
        let purpleBright = NSColor(srgbRed: 226/255, green: 196/255, blue: 255/255, alpha: 1.0)
        let title = L10n.t("hud_badge_cmd")
        setBadge(title: title, dotColor: NSColor.systemPurple, textColor: purpleBright, pulsing: true)
        waveformView.setMode(.recording)
        updateCommandTimerDisplay(elapsed: CFAbsoluteTimeGetCurrent() - phaseStartTime)
        announceVoiceOver(title)
    }

    public func showRefining() {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        enterProcessingPhase(
            badgeTitle: L10n.t("hud_badge_refine"),
            dotColor: AtelierTheme.goldBright,
            textColor: AtelierTheme.goldBright
        )
    }

    public func showTemporarySuccess(_ message: String) {
        noticeDismissTask?.cancel()
        liveTimerTask?.cancel()
        liveTimerTask = nil
        hideGeneration += 1
        commandSelectedCharCount = nil

        let badge = L10n.t("hud_badge_done")
        setBadge(title: badge, dotColor: AtelierTheme.statusGreen, textColor: AtelierTheme.ivory, pulsing: false)
        waveformView.stopAnimating()

        let concise = message.replacingOccurrences(of: "✓ ", with: "")
        textLabel.font = Self.statusTextFont
        textLabel.stringValue = concise
        textLabel.textColor = AtelierTheme.ivory

        let targetLeft = measuredLeftWidth(for: badge)
        let targetRight = measuredRightWidth(for: concise)

        if displayState == .showing {
            animateFrameIfNeeded(leftWidth: targetLeft, rightWidth: targetRight)
        } else {
            currentLeftWidth = targetLeft
            currentRightWidth = targetRight
            let targetFrame = centeredFrame(leftWidth: targetLeft, rightWidth: targetRight)
            panel.setFrame(targetFrame, display: true)
            layoutSubviews(width: targetFrame.width)
            presentWithSpringAnimation()
        }
        announceVoiceOver("\(badge): \(concise)")

        let currentGen = hideGeneration
        noticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard let self = self, !Task.isCancelled, self.hideGeneration == currentGen else { return }
            self.hide(completion: nil)
        }
    }

    public func showTemporaryNotice(_ message: String) {
        let style: HUDNoticeStyle = message.contains("🔒") ? .security : .info
        showTemporaryNotice(message, style: style)
    }

    public func showTemporaryNotice(_ message: String, style: HUDNoticeStyle) {
        noticeDismissTask?.cancel()
        liveTimerTask?.cancel()
        liveTimerTask = nil
        hideGeneration += 1
        commandSelectedCharCount = nil

        let badgeTitle: String
        let dotColor: NSColor
        let holdNanos: UInt64
        switch style {
        case .security:
            badgeTitle = L10n.t("hud_badge_guard")
            dotColor = .systemOrange
            holdNanos = 3_200_000_000
        case .error:
            badgeTitle = L10n.t("hud_badge_notice")
            dotColor = AtelierTheme.statusRed
            holdNanos = 3_200_000_000
        case .warning:
            badgeTitle = L10n.t("hud_badge_notice")
            dotColor = .systemOrange
            holdNanos = 2_600_000_000
        case .info:
            badgeTitle = L10n.t("hud_badge_notice")
            dotColor = AtelierTheme.goldBright
            holdNanos = 2_000_000_000
        }

        setBadge(title: badgeTitle, dotColor: dotColor, textColor: AtelierTheme.goldBright, pulsing: false)
        waveformView.startAnimating()
        waveformView.setMode(.refining)

        let concise = message.replacingOccurrences(of: "🔒 ", with: "")
        textLabel.font = Self.statusTextFont
        textLabel.stringValue = concise
        textLabel.textColor = AtelierTheme.goldBright

        let targetLeft = measuredLeftWidth(for: badgeTitle)
        let targetRight = measuredRightWidth(for: concise)

        if displayState == .showing {
            animateFrameIfNeeded(leftWidth: targetLeft, rightWidth: targetRight)
        } else {
            currentLeftWidth = targetLeft
            currentRightWidth = targetRight
            let targetFrame = centeredFrame(leftWidth: targetLeft, rightWidth: targetRight)
            panel.setFrame(targetFrame, display: true)
            layoutSubviews(width: targetFrame.width)
            presentWithSpringAnimation()
        }
        announceVoiceOver("\(badgeTitle): \(concise)")

        let currentGen = hideGeneration
        noticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: holdNanos)
            guard let self = self, !Task.isCancelled, self.hideGeneration == currentGen else { return }
            self.hide(completion: nil)
        }
    }

    public func hide(completion: (() -> Void)? = nil) {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        liveTimerTask?.cancel()
        liveTimerTask = nil

        switch displayState {
        case .hidden:
            waveformView.stopAnimating()
            lockedVisibleFrame = nil
            completion?()
            return
        case .hiding:
            if let completion = completion {
                pendingHideCompletions.append(completion)
            }
            return
        case .showing:
            displayState = .hiding
            if let completion = completion {
                pendingHideCompletions.append(completion)
            }
        }

        hideGeneration += 1
        let expectedGeneration = hideGeneration

        guard let layer = effectView.layer else {
            waveformView.stopAnimating()
            panel.orderOut(nil)
            displayState = .hidden
            lockedVisibleFrame = nil
            flushHideCompletions()
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !reduceMotion {
            let currentTransform = layer.presentation()?.transform ?? layer.transform
            layer.removeAllAnimations()
            layer.transform = currentTransform

            let endTransform = centeredScaleTransform(scale: 0.88, for: layer)
            let scaleOut = CABasicAnimation(keyPath: "transform")
            scaleOut.fromValue = NSValue(caTransform3D: currentTransform)
            scaleOut.toValue = NSValue(caTransform3D: endTransform)
            scaleOut.duration = Self.exitDuration
            scaleOut.timingFunction = CAMediaTimingFunction(name: .easeIn)
            scaleOut.fillMode = .forwards
            scaleOut.isRemovedOnCompletion = false
            layer.add(scaleOut, forKey: "hudExitScale")
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? AtelierTheme.Motion.reduced : Self.exitDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self, self.hideGeneration == expectedGeneration else { return }
                self.waveformView.stopAnimating()
                self.panel.orderOut(nil)
                self.effectView.layer?.removeAllAnimations()
                self.effectView.layer?.transform = CATransform3DIdentity
                self.panel.alphaValue = 1.0
                self.displayState = .hidden
                self.lockedVisibleFrame = nil
                self.flushHideCompletions()
            }
        })
    }

    // MARK: - Phase & Timer Helpers

    private enum TimerDisplayMode {
        case recording
        case processing
    }

    private func enterProcessingPhase(badgeTitle: String, dotColor: NSColor, textColor: NSColor) {
        liveTimerTask?.cancel()
        liveTimerTask = nil
        phaseStartTime = CFAbsoluteTimeGetCurrent()
        commandSelectedCharCount = nil

        setBadge(title: badgeTitle, dotColor: dotColor, textColor: textColor, pulsing: true)
        waveformView.setMode(.refining)

        textLabel.font = Self.timerFont
        textLabel.textColor = AtelierTheme.goldBright
        textLabel.stringValue = "0.0s"
        animateFrameIfNeeded(leftWidth: measuredLeftWidth(for: badgeTitle), rightWidth: measuredRightWidth(for: "0.0s"))
        startLiveTimer(mode: .processing)
        announceVoiceOver(badgeTitle)
    }

    private func startLiveTimer(mode: TimerDisplayMode) {
        let gen = hideGeneration
        liveTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self = self, !Task.isCancelled, self.hideGeneration == gen else { return }
                let elapsed = max(0, CFAbsoluteTimeGetCurrent() - self.phaseStartTime)
                switch mode {
                case .recording:
                    if self.commandSelectedCharCount != nil {
                        self.updateCommandTimerDisplay(elapsed: elapsed)
                    } else {
                        let mins = Int(elapsed) / 60
                        let secs = elapsed - Double(mins * 60)
                        let formatted = String(format: "%02d:%04.1f", mins, secs)
                        self.textLabel.stringValue = formatted
                    }
                case .processing:
                    let formatted = String(format: "%.1fs", elapsed)
                    self.textLabel.stringValue = formatted
                }
            }
        }
    }

    private func updateCommandTimerDisplay(elapsed: Double) {
        let count = commandSelectedCharCount ?? 0
        let mins = Int(elapsed) / 60
        let secs = elapsed - Double(mins * 60)
        let charsPart = String(format: L10n.t("hud_chars_fmt"), count)
        let label = String(format: "%@ · %02d:%04.1f", charsPart, mins, secs)
        textLabel.stringValue = label
        animateFrameIfNeeded(leftWidth: measuredLeftWidth(for: statusBadgeLabel.stringValue), rightWidth: measuredRightWidth(for: label))
    }

    private func announceVoiceOver(_ message: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    private func flushHideCompletions() {
        let callbacks = pendingHideCompletions
        pendingHideCompletions.removeAll()
        for callback in callbacks {
            callback()
        }
    }

    private func presentWithSpringAnimation() {
        let wasHiding = (displayState == .hiding)
        flushHideCompletions()
        applyAccessibilityMaterialIfNeeded()
        guard let layer = effectView.layer else {
            panel.alphaValue = 1.0
            panel.orderFrontRegardless()
            displayState = .showing
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let currentTransform = wasHiding ? (layer.presentation()?.transform ?? layer.transform) : centeredScaleTransform(scale: 0.86, for: layer)
        layer.removeAllAnimations()
        if !wasHiding {
            panel.alphaValue = 0.0
        }
        panel.orderFrontRegardless()
        displayState = .showing

        if reduceMotion {
            layer.transform = CATransform3DIdentity
            NSAnimationContext.runAnimationGroup { context in
                context.duration = AtelierTheme.Motion.reduced
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1.0
            }
            return
        }

        layer.transform = currentTransform
        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: currentTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 0.65
        spring.stiffness = 460
        spring.damping = 26
        spring.initialVelocity = 3.5
        spring.duration = Self.entryDuration
        spring.fillMode = .forwards
        spring.isRemovedOnCompletion = true

        layer.transform = CATransform3DIdentity
        layer.add(spring, forKey: "hudEntrySpring")

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.10
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
        }
    }

    private func applyAccessibilityMaterialIfNeeded() {
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        if reduceTransparency {
            effectView.state = .inactive
            emeraldGradient.opacity = 1.0
            effectView.layer?.borderColor = AtelierTheme.goldBright.withAlphaComponent(0.92).cgColor
            effectView.layer?.borderWidth = 1.5
        } else {
            effectView.state = .active
            emeraldGradient.opacity = 0.96
            effectView.layer?.borderColor = AtelierTheme.goldBright.withAlphaComponent(0.78).cgColor
            effectView.layer?.borderWidth = 1.25
        }
    }

    private func layoutSubviews(width: CGFloat) {
        let leftW = currentLeftWidth
        let centerW = Self.centerSectionWidth
        let rightW = max(Self.baseRightWidth, width - leftW - centerW)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emeraldGradient.frame = CGRect(x: 0, y: 0, width: width, height: Self.panelHeight)
        CATransaction.commit()

        let badgeInnerW = max(60, leftW - 26)
        statusBadgeView.frame = NSRect(x: 14, y: (Self.panelHeight - Self.badgeHeight) / 2.0, width: badgeInnerW, height: Self.badgeHeight)
        statusDotView.frame = NSRect(x: 4, y: (Self.badgeHeight - Self.statusDotSize) / 2.0, width: Self.statusDotSize, height: Self.statusDotSize)
        statusBadgeLabel.frame = NSRect(x: 22, y: (Self.badgeHeight - 20) / 2.0, width: max(48, badgeInnerW - 24), height: 20)

        leftDividerView.frame = NSRect(x: leftW, y: 14, width: Self.dividerWidth, height: Self.panelHeight - 28)
        waveformView.frame = NSRect(
            x: leftW + (centerW - WaveformView.preferredSize.width) / 2.0,
            y: (Self.panelHeight - WaveformView.preferredSize.height) / 2.0,
            width: WaveformView.preferredSize.width,
            height: WaveformView.preferredSize.height
        )
        rightDividerView.frame = NSRect(x: leftW + centerW, y: 14, width: Self.dividerWidth, height: Self.panelHeight - 28)
        textLabel.frame = NSRect(x: leftW + centerW + 10, y: (Self.panelHeight - 22) / 2.0, width: max(50, rightW - 22), height: 22)
    }

    private func setBadge(title: String, dotColor: NSColor, textColor: NSColor, pulsing: Bool) {
        statusBadgeLabel.stringValue = title
        statusBadgeLabel.textColor = textColor
        setStatusDot(color: dotColor, pulsing: pulsing)
    }

    private func measuredLeftWidth(for title: String) -> CGFloat {
        let font = statusBadgeLabel.font ?? Self.badgeFont
        let measured = ceil((title as NSString).size(withAttributes: [.font: font]).width) + 52
        return max(Self.baseLeftWidth, min(Self.maxLeftWidth, measured))
    }

    private func measuredRightWidth(for text: String) -> CGFloat {
        let font = textLabel.font ?? Self.timerFont
        let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 32
        return max(Self.baseRightWidth, min(Self.maxRightWidth, measured))
    }

    private func animateFrameIfNeeded(leftWidth: CGFloat, rightWidth: CGFloat) {
        guard abs(leftWidth - currentLeftWidth) > 2 || abs(rightWidth - currentRightWidth) > 2 else { return }
        currentLeftWidth = leftWidth
        currentRightWidth = rightWidth

        let targetFrame = centeredFrame(leftWidth: leftWidth, rightWidth: rightWidth)
        layoutSubviews(width: targetFrame.width)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? AtelierTheme.Motion.reduced : Self.resizeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(targetFrame, display: true)
        }
    }

    private static func totalWidth(leftWidth: CGFloat, rightWidth: CGFloat) -> CGFloat {
        leftWidth + centerSectionWidth + rightWidth
    }

    private func setStatusDot(color: NSColor, pulsing: Bool) {
        guard let dotLayer = statusDotView.layer else { return }
        dotLayer.removeAllAnimations()
        dotLayer.backgroundColor = color.cgColor
        dotLayer.shadowColor = color.cgColor
        dotLayer.opacity = 1.0

        if pulsing && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1.0
            pulse.toValue = 0.30
            pulse.duration = AtelierTheme.Motion.pulseCadence
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dotLayer.add(pulse, forKey: "statusDotPulse")
        }
    }

    private func centeredFrame(leftWidth: CGFloat, rightWidth: CGFloat) -> NSRect {
        let width = Self.totalWidth(leftWidth: leftWidth, rightWidth: rightWidth)
        let visibleFrame = lockedVisibleFrame ?? activeScreen()?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = round(visibleFrame.midX - width / 2.0)
        let y = round(visibleFrame.minY + Self.bottomMargin)
        return NSRect(x: x, y: y, width: width, height: Self.panelHeight)
    }

    private func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
    }

    private func centeredScaleTransform(scale: CGFloat, for layer: CALayer) -> CATransform3D {
        let offsetX = (0.5 - layer.anchorPoint.x) * layer.bounds.width
        let offsetY = (0.5 - layer.anchorPoint.y) * layer.bounds.height
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, offsetX, offsetY, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -offsetX, -offsetY, 0)
        return t
    }
}
