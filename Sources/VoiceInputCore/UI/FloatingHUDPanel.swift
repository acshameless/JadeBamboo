import AppKit
import QuartzCore

/// Frameless capsule-shaped floating HUD panel centered at the bottom of the screen.
/// Uses NSPanel (.nonactivatingPanel) + NSVisualEffectView (.hudWindow), height 56px, corner radius 28px.
@MainActor
public final class FloatingHUDPanel: HUDPresenting {
    private static let panelHeight: CGFloat = 48
    private static let cornerRadius: CGFloat = 24
    private static let minTextWidth: CGFloat = 112
    private static let maxTextWidth: CGFloat = 520
    private static let leftPadding: CGFloat = 10
    private static let badgeWidth: CGFloat = 68
    private static let badgeHeight: CGFloat = 26
    private static let statusDotSize: CGFloat = 7
    private static let badgeToWaveformSpacing: CGFloat = 10
    private static let dividerWidth: CGFloat = 1
    private static let interItemSpacing: CGFloat = 10
    private static let rightPadding: CGFloat = 16
    private static let bottomMargin: CGFloat = 76

    private static let entryDuration: TimeInterval = 0.16
    private static let resizeDuration: TimeInterval = 0.16
    private static let exitDuration: TimeInterval = 0.16

    private let panel: NSPanel
    private let effectView: NSVisualEffectView
    private let emeraldTintView: NSView
    private let emeraldGradient: CAGradientLayer
    private let statusBadgeView: NSView
    private let statusDotView: NSView
    private let statusBadgeLabel: NSTextField
    private let waveformView: WaveformView
    private let dividerView: NSView
    private let textLabel: NSTextField

    private enum DisplayState {
        case hidden
        case showing
        case hiding
    }

    private var currentTextWidth: CGFloat = FloatingHUDPanel.minTextWidth
    private var displayState: DisplayState = .hidden
    private var hideGeneration = 0
    private var pendingHideCompletions: [() -> Void] = []
    private var noticeDismissTask: Task<Void, Never>?
    private var recordingTimerTask: Task<Void, Never>?
    private var recordingStartTime: CFAbsoluteTime = 0
    private var recordingBasePlaceholder: String = "Listening…"

    public init() {
        let initialWidth = Self.totalWidth(forTextWidth: Self.minTextWidth)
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
        effectView.layer?.borderColor = AtelierTheme.goldBright.withAlphaComponent(0.75).cgColor

        // Dedicated Venetian Emerald Jade lacquer overlay so macOS .hudWindow never turns the capsule black
        let emeraldTintView = NSView(frame: initialRect)
        emeraldTintView.autoresizingMask = [.width, .height]
        emeraldTintView.wantsLayer = true
        let emeraldGradient = CAGradientLayer()
        emeraldGradient.colors = [
            NSColor(srgbRed: 17/255, green: 68/255, blue: 58/255, alpha: 0.94).cgColor,
            AtelierTheme.emeraldDeep.withAlphaComponent(0.96).cgColor
        ]
        emeraldGradient.startPoint = CGPoint(x: 0.5, y: 1.0)
        emeraldGradient.endPoint = CGPoint(x: 0.5, y: 0.0)
        emeraldGradient.frame = initialRect
        emeraldTintView.layer?.addSublayer(emeraldGradient)

        // Left Status Pill Badge: unmistakably shows current state (聆听 / 转写 / 润色 / 指令 / 完成 / 提示)
        let statusBadgeView = NSView(frame: NSRect(
            x: Self.leftPadding,
            y: (Self.panelHeight - Self.badgeHeight) / 2.0,
            width: Self.badgeWidth,
            height: Self.badgeHeight
        ))
        statusBadgeView.wantsLayer = true
        statusBadgeView.layer?.cornerRadius = Self.badgeHeight / 2.0
        statusBadgeView.layer?.backgroundColor = AtelierTheme.emeraldDeep.withAlphaComponent(0.85).cgColor
        statusBadgeView.layer?.borderWidth = 0.85
        statusBadgeView.layer?.borderColor = AtelierTheme.gold.withAlphaComponent(0.55).cgColor

        let statusDotView = NSView(frame: NSRect(
            x: 10,
            y: (Self.badgeHeight - Self.statusDotSize) / 2.0,
            width: Self.statusDotSize,
            height: Self.statusDotSize
        ))
        statusDotView.wantsLayer = true
        statusDotView.layer?.cornerRadius = Self.statusDotSize / 2.0
        statusDotView.layer?.backgroundColor = AtelierTheme.statusRed.cgColor
        statusDotView.layer?.shadowColor = AtelierTheme.statusRed.cgColor
        statusDotView.layer?.shadowOpacity = 0.85
        statusDotView.layer?.shadowRadius = 4.0
        statusDotView.layer?.shadowOffset = .zero

        let statusBadgeLabel = NSTextField(labelWithString: L10n.t("hud_badge_listen"))
        statusBadgeLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        statusBadgeLabel.textColor = AtelierTheme.goldBright
        statusBadgeLabel.alignment = .left
        statusBadgeLabel.backgroundColor = .clear
        statusBadgeLabel.isBezeled = false
        statusBadgeLabel.isEditable = false
        statusBadgeLabel.isSelectable = false
        statusBadgeLabel.frame = NSRect(x: 21, y: 5, width: Self.badgeWidth - 25, height: 16)

        statusBadgeView.addSubview(statusDotView)
        statusBadgeView.addSubview(statusBadgeLabel)

        let waveformX = Self.leftPadding + Self.badgeWidth + Self.badgeToWaveformSpacing
        let waveformView = WaveformView(frame: NSRect(
            x: waveformX,
            y: (Self.panelHeight - WaveformView.preferredSize.height) / 2.0,
            width: WaveformView.preferredSize.width,
            height: WaveformView.preferredSize.height
        ))

        let dividerX = waveformX + WaveformView.preferredSize.width + Self.interItemSpacing
        let dividerView = NSView(frame: NSRect(
            x: dividerX,
            y: 12,
            width: Self.dividerWidth,
            height: Self.panelHeight - 24
        ))
        dividerView.wantsLayer = true
        dividerView.layer?.backgroundColor = AtelierTheme.gold.withAlphaComponent(0.35).cgColor

        let textLabel = NSTextField(labelWithString: "")
        textLabel.font = NSFont.systemFont(ofSize: 14, weight: .medium)
        textLabel.textColor = AtelierTheme.ivory
        textLabel.lineBreakMode = .byTruncatingHead
        textLabel.maximumNumberOfLines = 1
        textLabel.usesSingleLineMode = true
        textLabel.alignment = .left
        textLabel.backgroundColor = .clear
        textLabel.isBezeled = false
        textLabel.isEditable = false
        textLabel.isSelectable = false
        textLabel.cell?.truncatesLastVisibleLine = true

        let labelX = dividerX + Self.dividerWidth + Self.interItemSpacing
        let labelHeight: CGFloat = 22
        textLabel.frame = NSRect(
            x: labelX,
            y: (Self.panelHeight - labelHeight) / 2.0,
            width: Self.minTextWidth,
            height: labelHeight
        )
        textLabel.autoresizingMask = [.width]

        effectView.addSubview(emeraldTintView)
        effectView.addSubview(statusBadgeView)
        effectView.addSubview(waveformView)
        effectView.addSubview(dividerView)
        effectView.addSubview(textLabel)
        panel.contentView = effectView

        self.panel = panel
        self.effectView = effectView
        self.emeraldTintView = emeraldTintView
        self.emeraldGradient = emeraldGradient
        self.statusBadgeView = statusBadgeView
        self.statusDotView = statusDotView
        self.statusBadgeLabel = statusBadgeLabel
        self.waveformView = waveformView
        self.dividerView = dividerView
        self.textLabel = textLabel
    }

    public func showRecording(placeholder: String = "Listening…") {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        hideGeneration += 1
        recordingStartTime = CFAbsoluteTimeGetCurrent()
        recordingBasePlaceholder = placeholder
        currentTextWidth = Self.minTextWidth
        textLabel.stringValue = placeholder
        textLabel.textColor = AtelierTheme.ivoryMuted

        applyAccessibilityMaterialIfNeeded()
        panel.setAccessibilityRole(.popover)
        panel.setAccessibilityLabel("VoiceInput Dictation Status")

        let targetFrame = centeredFrame(forTextWidth: Self.minTextWidth)
        panel.setFrame(targetFrame, display: true)
        syncEmeraldGradientFrame(width: targetFrame.width)
        setBadge(
            title: L10n.t("hud_badge_listen"),
            dotColor: AtelierTheme.statusRed,
            textColor: AtelierTheme.goldBright,
            fillColor: AtelierTheme.emeraldDeep.withAlphaComponent(0.90),
            borderColor: AtelierTheme.gold.withAlphaComponent(0.60),
            pulsing: true
        )
        waveformView.startAnimating()
        waveformView.setMode(.recording)

        presentWithSpringAnimation()

        // Live elapsed timer confirms active capture immediately for batch engines (Whisper / Qwen3)
        let gen = hideGeneration
        recordingTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self = self, !Task.isCancelled, self.hideGeneration == gen else { return }
                let elapsed = CFAbsoluteTimeGetCurrent() - self.recordingStartTime
                if elapsed >= 0.3 {
                    let label = String(format: "%@  %.1fs", self.recordingBasePlaceholder, elapsed)
                    self.textLabel.stringValue = label
                    self.animateWidthIfNeeded(for: label)
                }
            }
        }
    }

    public func updateAudioLevel(_ normalizedRMS: Double) {
        waveformView.setAudioLevel(normalizedRMS)
    }

    public func updateTranscript(_ text: String) {
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let fallback = L10n.t("hud_listening")
            textLabel.stringValue = fallback
            textLabel.textColor = AtelierTheme.ivoryMuted
            animateWidthIfNeeded(for: fallback)
        } else {
            if trimmed == L10n.t("hud_transcribing") {
                setBadge(
                    title: L10n.t("hud_badge_transcribe"),
                    dotColor: AtelierTheme.goldBright,
                    textColor: AtelierTheme.goldBright,
                    fillColor: AtelierTheme.gold.withAlphaComponent(0.18),
                    borderColor: AtelierTheme.goldBright.withAlphaComponent(0.75),
                    pulsing: true
                )
            }
            textLabel.stringValue = trimmed
            textLabel.textColor = AtelierTheme.ivory
            animateWidthIfNeeded(for: trimmed)
        }
    }

    /// Dual-tone streaming caption rendering: confirmed `stablePrefix` in crisp Ivory,
    /// live unconfirmed `partialTail` in soft Jade-Ivory so the user sees live convergence with zero jitter.
    public func updateStreamingTranscript(stablePrefix: String, partialTail: String) {
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        let combined = stablePrefix + partialTail
        guard !combined.isEmpty else {
            updateTranscript("")
            return
        }
        let font = textLabel.font ?? NSFont.systemFont(ofSize: 14, weight: .medium)
        let attr = NSMutableAttributedString()
        if !stablePrefix.isEmpty {
            attr.append(NSAttributedString(string: stablePrefix, attributes: [
                .font: font,
                .foregroundColor: AtelierTheme.ivory
            ]))
        }
        if !partialTail.isEmpty {
            attr.append(NSAttributedString(string: partialTail, attributes: [
                .font: font,
                .foregroundColor: AtelierTheme.ivoryMuted
            ]))
        }
        textLabel.attributedStringValue = attr
        animateWidthIfNeeded(for: combined)
    }

    public func showCommandMode(selectedCharCount: Int) {
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        setBadge(
            title: L10n.t("hud_badge_cmd"),
            dotColor: NSColor.systemPurple,
            textColor: NSColor(srgbRed: 230/255, green: 205/255, blue: 255/255, alpha: 1.0),
            fillColor: NSColor.systemPurple.withAlphaComponent(0.26),
            borderColor: NSColor.systemPurple.withAlphaComponent(0.85),
            pulsing: true
        )
        waveformView.setMode(.recording)
        let label = "\(L10n.t("hud_cmd_mode")) (\(selectedCharCount))"
        textLabel.stringValue = label
        textLabel.textColor = AtelierTheme.goldBright
        animateWidthIfNeeded(for: label)
    }

    public func showRefining() {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        setBadge(
            title: L10n.t("hud_badge_refine"),
            dotColor: AtelierTheme.goldBright,
            textColor: AtelierTheme.emeraldDeep,
            fillColor: AtelierTheme.goldBright,
            borderColor: AtelierTheme.goldBright,
            pulsing: true
        )
        waveformView.setMode(.refining)
        let label = L10n.t("hud_refining")
        textLabel.stringValue = label
        textLabel.textColor = AtelierTheme.goldBright
        animateWidthIfNeeded(for: label)
    }

    public func showTemporarySuccess(_ message: String) {
        noticeDismissTask?.cancel()
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        hideGeneration += 1
        setBadge(
            title: L10n.t("hud_badge_done"),
            dotColor: AtelierTheme.statusGreen,
            textColor: AtelierTheme.ivory,
            fillColor: AtelierTheme.statusGreen.withAlphaComponent(0.28),
            borderColor: AtelierTheme.statusGreen.withAlphaComponent(0.85),
            pulsing: false
        )
        waveformView.stopAnimating()
        textLabel.stringValue = message
        textLabel.textColor = AtelierTheme.ivory

        if displayState == .showing {
            animateWidthIfNeeded(for: message)
        } else {
            let measuredWidth = measuredTextWidth(for: message)
            currentTextWidth = measuredWidth
            let targetFrame = centeredFrame(forTextWidth: measuredWidth)
            panel.setFrame(targetFrame, display: true)
            syncEmeraldGradientFrame(width: targetFrame.width)
            presentWithSpringAnimation()
        }

        let currentGen = hideGeneration
        noticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard let self = self, !Task.isCancelled, self.hideGeneration == currentGen else { return }
            self.hide(completion: nil)
        }
    }

    public func showTemporaryNotice(_ message: String) {
        noticeDismissTask?.cancel()
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        hideGeneration += 1
        setBadge(
            title: L10n.t("hud_badge_notice"),
            dotColor: .systemOrange,
            textColor: AtelierTheme.goldBright,
            fillColor: NSColor.systemOrange.withAlphaComponent(0.22),
            borderColor: NSColor.systemOrange.withAlphaComponent(0.80),
            pulsing: false
        )
        waveformView.setMode(.refining)
        textLabel.stringValue = message
        textLabel.textColor = AtelierTheme.goldBright

        if displayState == .showing {
            animateWidthIfNeeded(for: message)
        } else {
            let measuredWidth = measuredTextWidth(for: message)
            currentTextWidth = measuredWidth
            let targetFrame = centeredFrame(forTextWidth: measuredWidth)
            panel.setFrame(targetFrame, display: true)
            syncEmeraldGradientFrame(width: targetFrame.width)
            presentWithSpringAnimation()
        }

        let currentGen = hideGeneration
        noticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard let self = self, !Task.isCancelled, self.hideGeneration == currentGen else { return }
            self.hide(completion: nil)
        }
    }

    public func hide(completion: (() -> Void)? = nil) {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        recordingTimerTask?.cancel()
        recordingTimerTask = nil

        switch displayState {
        case .hidden:
            waveformView.stopAnimating()
            completion?()
            return
        case .hiding:
            // Already fading out: do NOT stop waveform early; coalesce completion callbacks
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
            flushHideCompletions()
            return
        }

        // Respect macOS Reduce Motion: use brief crossfade without scale jump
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
            context.duration = reduceMotion ? 0.12 : Self.exitDuration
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
                self.flushHideCompletions()
            }
        })
    }

    private func flushHideCompletions() {
        let callbacks = pendingHideCompletions
        pendingHideCompletions.removeAll()
        for callback in callbacks {
            callback()
        }
    }

    private func presentWithSpringAnimation() {
        flushHideCompletions()
        applyAccessibilityMaterialIfNeeded()
        guard let layer = effectView.layer else {
            panel.alphaValue = 1.0
            panel.orderFrontRegardless()
            displayState = .showing
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        layer.removeAllAnimations()
        panel.alphaValue = 0.0
        panel.orderFrontRegardless()
        displayState = .showing

        if reduceMotion {
            layer.transform = CATransform3DIdentity
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1.0
            }
            return
        }

        let startTransform = centeredScaleTransform(scale: 0.86, for: layer)
        layer.transform = startTransform

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: startTransform)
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
            effectView.layer?.borderColor = AtelierTheme.goldBright.withAlphaComponent(0.90).cgColor
            effectView.layer?.borderWidth = 1.5
        } else {
            effectView.state = .active
            emeraldGradient.opacity = 0.96
            effectView.layer?.borderColor = AtelierTheme.goldBright.withAlphaComponent(0.75).cgColor
            effectView.layer?.borderWidth = 1.25
        }
    }

    private func syncEmeraldGradientFrame(width: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emeraldGradient.frame = CGRect(x: 0, y: 0, width: width, height: Self.panelHeight)
        CATransaction.commit()
    }

    private func setBadge(
        title: String,
        dotColor: NSColor,
        textColor: NSColor,
        fillColor: NSColor,
        borderColor: NSColor,
        pulsing: Bool
    ) {
        statusBadgeLabel.stringValue = title
        statusBadgeLabel.textColor = textColor
        statusBadgeView.layer?.backgroundColor = fillColor.cgColor
        statusBadgeView.layer?.borderColor = borderColor.cgColor
        setStatusDot(color: dotColor, pulsing: pulsing)
    }

    private func measuredTextWidth(for text: String) -> CGFloat {
        let font = textLabel.font ?? NSFont.systemFont(ofSize: 14, weight: .medium)
        let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 12
        return max(Self.minTextWidth, min(Self.maxTextWidth, measured))
    }

    private func animateWidthIfNeeded(for text: String) {
        let targetTextWidth = measuredTextWidth(for: text)

        guard abs(targetTextWidth - currentTextWidth) > 2 else { return }
        currentTextWidth = targetTextWidth

        let targetFrame = centeredFrame(forTextWidth: targetTextWidth)
        syncEmeraldGradientFrame(width: targetFrame.width)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.resizeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(targetFrame, display: true)
        }
    }

    private static func totalWidth(forTextWidth textWidth: CGFloat) -> CGFloat {
        leftPadding + badgeWidth + badgeToWaveformSpacing + WaveformView.preferredSize.width + interItemSpacing + dividerWidth + interItemSpacing + textWidth + rightPadding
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
            pulse.duration = 0.65
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dotLayer.add(pulse, forKey: "statusDotPulse")
        }
    }

    private func centeredFrame(forTextWidth textWidth: CGFloat) -> NSRect {
        let width = Self.totalWidth(forTextWidth: textWidth)
        let screen = activeScreen()
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = round(visibleFrame.midX - width / 2.0)
        let y = round(visibleFrame.minY + Self.bottomMargin)
        return NSRect(x: x, y: y, width: width, height: Self.panelHeight)
    }

    private func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
    }

    /// Computes a scale transform around the layer's visual center regardless of its anchorPoint.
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
