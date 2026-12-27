import AppKit
import QuartzCore

/// Three-section Venetian Emerald & Antique Gold Xianxia floating HUD capsule:
/// [ Left: 4-char Xianxia skill badge (传音法阵 / 凝声成字 / 神识润色 / 灵识改写 / 落字成章) ]
/// [ Center: 5-bar real-time golden bamboo waveform + spiritual-qi shimmer effect ]
/// [ Right: Crisp monospaced live timer (00:01.4) or concise commit telemetry — zero duplicate copy ]
@MainActor
public final class FloatingHUDPanel: HUDPresenting {
    private static let panelHeight: CGFloat = 48
    private static let cornerRadius: CGFloat = 24
    private static let minRightWidth: CGFloat = 72
    private static let maxRightWidth: CGFloat = 260
    private static let leftPadding: CGFloat = 10
    private static let badgeWidth: CGFloat = 96
    private static let badgeHeight: CGFloat = 28
    private static let statusDotSize: CGFloat = 7
    private static let sectionSpacing: CGFloat = 11
    private static let dividerWidth: CGFloat = 1
    private static let rightPadding: CGFloat = 16
    private static let bottomMargin: CGFloat = 76

    private static let entryDuration: TimeInterval = 0.16
    private static let resizeDuration: TimeInterval = 0.16
    private static let exitDuration: TimeInterval = 0.16

    private let panel: NSPanel
    private let effectView: NSVisualEffectView
    private let emeraldTintView: NSView
    private let emeraldGradient: CAGradientLayer
    private let qiShimmerLayer: CAGradientLayer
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

    private var currentRightWidth: CGFloat = FloatingHUDPanel.minRightWidth
    private var displayState: DisplayState = .hidden
    private var hideGeneration = 0
    private var pendingHideCompletions: [() -> Void] = []
    private var noticeDismissTask: Task<Void, Never>?
    private var liveTimerTask: Task<Void, Never>?
    private var phaseStartTime: CFAbsoluteTime = 0
    private var commandSelectedCharCount: Int? = nil

    public init() {
        let initialWidth = Self.totalWidth(forRightWidth: Self.minRightWidth)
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

        // Subtle Xianxia "灵气扫过" (spiritual-qi golden sheen) sweep layer for active skill states
        let qiShimmerLayer = CAGradientLayer()
        qiShimmerLayer.colors = [
            NSColor.clear.cgColor,
            AtelierTheme.goldBright.withAlphaComponent(0.16).cgColor,
            NSColor.clear.cgColor
        ]
        qiShimmerLayer.locations = [0.0, 0.5, 1.0]
        qiShimmerLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        qiShimmerLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        qiShimmerLayer.frame = CGRect(x: -140, y: 0, width: 140, height: Self.panelHeight)
        qiShimmerLayer.opacity = 0.0
        emeraldTintView.layer?.addSublayer(qiShimmerLayer)

        // Section 1 (Left): Xianxia Skill Badge (传音法阵 / 凝声成字 / 神识润色 / 灵识改写 / 落字成章)
        let statusBadgeView = NSView(frame: NSRect(
            x: Self.leftPadding,
            y: (Self.panelHeight - Self.badgeHeight) / 2.0,
            width: Self.badgeWidth,
            height: Self.badgeHeight
        ))
        statusBadgeView.wantsLayer = true
        statusBadgeView.layer?.cornerRadius = Self.badgeHeight / 2.0
        statusBadgeView.layer?.backgroundColor = AtelierTheme.emeraldDeep.withAlphaComponent(0.90).cgColor
        statusBadgeView.layer?.borderWidth = 0.9
        statusBadgeView.layer?.borderColor = AtelierTheme.gold.withAlphaComponent(0.60).cgColor

        let statusDotView = NSView(frame: NSRect(
            x: 11,
            y: (Self.badgeHeight - Self.statusDotSize) / 2.0,
            width: Self.statusDotSize,
            height: Self.statusDotSize
        ))
        statusDotView.wantsLayer = true
        statusDotView.layer?.cornerRadius = Self.statusDotSize / 2.0
        statusDotView.layer?.backgroundColor = AtelierTheme.statusRed.cgColor
        statusDotView.layer?.shadowColor = AtelierTheme.statusRed.cgColor
        statusDotView.layer?.shadowOpacity = 0.9
        statusDotView.layer?.shadowRadius = 4.5
        statusDotView.layer?.shadowOffset = .zero

        let statusBadgeLabel = NSTextField(labelWithString: L10n.t("hud_badge_listen"))
        statusBadgeLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        statusBadgeLabel.textColor = AtelierTheme.goldBright
        statusBadgeLabel.alignment = .left
        statusBadgeLabel.backgroundColor = .clear
        statusBadgeLabel.isBezeled = false
        statusBadgeLabel.isEditable = false
        statusBadgeLabel.isSelectable = false
        statusBadgeLabel.frame = NSRect(x: 23, y: 5, width: Self.badgeWidth - 28, height: 18)

        statusBadgeView.addSubview(statusDotView)
        statusBadgeView.addSubview(statusBadgeLabel)

        let leftDivX = Self.leftPadding + Self.badgeWidth + Self.sectionSpacing
        let leftDividerView = NSView(frame: NSRect(
            x: leftDivX,
            y: 13,
            width: Self.dividerWidth,
            height: Self.panelHeight - 26
        ))
        leftDividerView.wantsLayer = true
        leftDividerView.layer?.backgroundColor = AtelierTheme.gold.withAlphaComponent(0.32).cgColor

        // Section 2 (Center): Real-time 5-bar golden bamboo waveform
        let waveformX = leftDivX + Self.dividerWidth + Self.sectionSpacing
        let waveformView = WaveformView(frame: NSRect(
            x: waveformX,
            y: (Self.panelHeight - WaveformView.preferredSize.height) / 2.0,
            width: WaveformView.preferredSize.width,
            height: WaveformView.preferredSize.height
        ))

        let rightDivX = waveformX + WaveformView.preferredSize.width + Self.sectionSpacing
        let rightDividerView = NSView(frame: NSRect(
            x: rightDivX,
            y: 13,
            width: Self.dividerWidth,
            height: Self.panelHeight - 26
        ))
        rightDividerView.wantsLayer = true
        rightDividerView.layer?.backgroundColor = AtelierTheme.gold.withAlphaComponent(0.32).cgColor

        // Section 3 (Right): Monospaced timer or concise result telemetry (zero duplicate copy)
        let textLabel = NSTextField(labelWithString: "00:00.0")
        textLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .medium)
        textLabel.textColor = AtelierTheme.ivory
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.maximumNumberOfLines = 1
        textLabel.usesSingleLineMode = true
        textLabel.alignment = .center
        textLabel.backgroundColor = .clear
        textLabel.isBezeled = false
        textLabel.isEditable = false
        textLabel.isSelectable = false

        let labelX = rightDivX + Self.dividerWidth + Self.sectionSpacing
        let labelHeight: CGFloat = 20
        textLabel.frame = NSRect(
            x: labelX,
            y: (Self.panelHeight - labelHeight) / 2.0,
            width: Self.minRightWidth,
            height: labelHeight
        )
        textLabel.autoresizingMask = [.width]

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
        self.qiShimmerLayer = qiShimmerLayer
        self.statusBadgeView = statusBadgeView
        self.statusDotView = statusDotView
        self.statusBadgeLabel = statusBadgeLabel
        self.leftDividerView = leftDividerView
        self.waveformView = waveformView
        self.rightDividerView = rightDividerView
        self.textLabel = textLabel
    }

    public func showRecording(placeholder: String = "") {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        liveTimerTask?.cancel()
        liveTimerTask = nil
        hideGeneration += 1
        phaseStartTime = CFAbsoluteTimeGetCurrent()
        commandSelectedCharCount = nil

        let isHandsFree = placeholder.contains("🔒")
        let badgeTitle = isHandsFree ? L10n.t("hud_badge_locked") : L10n.t("hud_badge_listen")
        let dotColor = isHandsFree ? AtelierTheme.goldBright : AtelierTheme.statusRed

        applyAccessibilityMaterialIfNeeded()
        panel.setAccessibilityRole(.popover)
        panel.setAccessibilityLabel("JadeBamboo Dictation Status")

        setBadge(
            title: badgeTitle,
            dotColor: dotColor,
            textColor: AtelierTheme.goldBright,
            fillColor: AtelierTheme.emeraldDeep.withAlphaComponent(0.92),
            borderColor: AtelierTheme.gold.withAlphaComponent(0.65),
            pulsing: true
        )
        stopQiShimmer()

        textLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .medium)
        textLabel.textColor = AtelierTheme.ivory
        textLabel.stringValue = "00:00.0"

        currentRightWidth = Self.minRightWidth
        let targetFrame = centeredFrame(forRightWidth: Self.minRightWidth)
        panel.setFrame(targetFrame, display: true)
        syncLayerFrames(width: targetFrame.width)

        waveformView.startAnimating()
        waveformView.setMode(.recording)
        presentWithSpringAnimation()
        startLiveTimer(mode: .recording)
    }

    public func updateAudioLevel(_ normalizedRMS: Double) {
        waveformView.setAudioLevel(normalizedRMS)
    }

    /// Keeps the clean 3-section layout (Skill | Waveform | Timer) without noisy partial subtitles;
    /// switches into the Decoding ("凝声成字") skill state with spiritual-qi shimmer when transcribing begins.
    public func updateTranscript(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == L10n.t("hud_transcribing") {
            enterProcessingPhase(
                badgeTitle: L10n.t("hud_badge_transcribe"),
                dotColor: AtelierTheme.goldBright,
                textColor: AtelierTheme.goldBright,
                fillColor: AtelierTheme.gold.withAlphaComponent(0.20),
                borderColor: AtelierTheme.goldBright.withAlphaComponent(0.80),
                shimmerColor: AtelierTheme.goldBright
            )
        } else if trimmed == L10n.t("hud_no_selection") {
            commandSelectedCharCount = nil
            setBadge(
                title: L10n.t("hud_badge_listen"),
                dotColor: AtelierTheme.statusRed,
                textColor: AtelierTheme.goldBright,
                fillColor: AtelierTheme.emeraldDeep.withAlphaComponent(0.92),
                borderColor: AtelierTheme.gold.withAlphaComponent(0.65),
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
        setBadge(
            title: L10n.t("hud_badge_cmd"),
            dotColor: NSColor.systemPurple,
            textColor: purpleBright,
            fillColor: NSColor.systemPurple.withAlphaComponent(0.28),
            borderColor: NSColor.systemPurple.withAlphaComponent(0.85),
            pulsing: true
        )
        startQiShimmer(tint: NSColor.systemPurple, duration: 1.5)
        waveformView.setMode(.recording)
        updateCommandTimerDisplay(elapsed: CFAbsoluteTimeGetCurrent() - phaseStartTime)
    }

    public func showRefining() {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        enterProcessingPhase(
            badgeTitle: L10n.t("hud_badge_refine"),
            dotColor: AtelierTheme.emeraldDeep,
            textColor: AtelierTheme.emeraldDeep,
            fillColor: AtelierTheme.goldBright,
            borderColor: AtelierTheme.goldBright,
            shimmerColor: AtelierTheme.goldBright
        )
    }

    public func showTemporarySuccess(_ message: String) {
        noticeDismissTask?.cancel()
        liveTimerTask?.cancel()
        liveTimerTask = nil
        hideGeneration += 1
        commandSelectedCharCount = nil

        setBadge(
            title: L10n.t("hud_badge_done"),
            dotColor: AtelierTheme.statusGreen,
            textColor: AtelierTheme.ivory,
            fillColor: AtelierTheme.statusGreen.withAlphaComponent(0.30),
            borderColor: AtelierTheme.statusGreen.withAlphaComponent(0.88),
            pulsing: false
        )
        startQiShimmer(tint: AtelierTheme.statusGreen, duration: 0.9)
        waveformView.stopAnimating()

        let concise = message.replacingOccurrences(of: "✓ ", with: "")
        textLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        textLabel.stringValue = concise
        textLabel.textColor = AtelierTheme.ivory

        if displayState == .showing {
            animateWidthIfNeeded(for: concise)
        } else {
            let measuredWidth = measuredRightWidth(for: concise)
            currentRightWidth = measuredWidth
            let targetFrame = centeredFrame(forRightWidth: measuredWidth)
            panel.setFrame(targetFrame, display: true)
            syncLayerFrames(width: targetFrame.width)
            presentWithSpringAnimation()
        }

        let currentGen = hideGeneration
        noticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard let self = self, !Task.isCancelled, self.hideGeneration == currentGen else { return }
            self.hide(completion: nil)
        }
    }

    public func showTemporaryNotice(_ message: String) {
        noticeDismissTask?.cancel()
        liveTimerTask?.cancel()
        liveTimerTask = nil
        hideGeneration += 1
        commandSelectedCharCount = nil

        let isGuard = message.contains("🔒")
        setBadge(
            title: isGuard ? L10n.t("hud_badge_guard") : L10n.t("hud_badge_notice"),
            dotColor: .systemOrange,
            textColor: AtelierTheme.goldBright,
            fillColor: NSColor.systemOrange.withAlphaComponent(0.22),
            borderColor: NSColor.systemOrange.withAlphaComponent(0.82),
            pulsing: false
        )
        stopQiShimmer()
        waveformView.setMode(.refining)

        let concise = message.replacingOccurrences(of: "🔒 ", with: "")
        textLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        textLabel.stringValue = concise
        textLabel.textColor = AtelierTheme.goldBright

        if displayState == .showing {
            animateWidthIfNeeded(for: concise)
        } else {
            let measuredWidth = measuredRightWidth(for: concise)
            currentRightWidth = measuredWidth
            let targetFrame = centeredFrame(forRightWidth: measuredWidth)
            panel.setFrame(targetFrame, display: true)
            syncLayerFrames(width: targetFrame.width)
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
        liveTimerTask?.cancel()
        liveTimerTask = nil
        stopQiShimmer()

        switch displayState {
        case .hidden:
            waveformView.stopAnimating()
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

    // MARK: - Xianxia Phase & Spiritual-Qi Shimmer

    private enum TimerDisplayMode {
        case recording
        case processing
    }

    private func enterProcessingPhase(
        badgeTitle: String,
        dotColor: NSColor,
        textColor: NSColor,
        fillColor: NSColor,
        borderColor: NSColor,
        shimmerColor: NSColor
    ) {
        liveTimerTask?.cancel()
        liveTimerTask = nil
        phaseStartTime = CFAbsoluteTimeGetCurrent()
        commandSelectedCharCount = nil

        setBadge(
            title: badgeTitle,
            dotColor: dotColor,
            textColor: textColor,
            fillColor: fillColor,
            borderColor: borderColor,
            pulsing: true
        )
        waveformView.setMode(.refining)
        startQiShimmer(tint: shimmerColor, duration: 1.15)

        textLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .medium)
        textLabel.textColor = AtelierTheme.goldBright
        textLabel.stringValue = "0.0s"
        animateWidthIfNeeded(for: "0.0s")
        startLiveTimer(mode: .processing)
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
        animateWidthIfNeeded(for: label)
    }

    private func startQiShimmer(tint: NSColor, duration: CFTimeInterval) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            stopQiShimmer()
            return
        }
        qiShimmerLayer.removeAllAnimations()
        qiShimmerLayer.colors = [
            NSColor.clear.cgColor,
            tint.withAlphaComponent(0.22).cgColor,
            NSColor.clear.cgColor
        ]
        qiShimmerLayer.opacity = 1.0
        let totalW = panel.frame.width
        let sweep = CABasicAnimation(keyPath: "position.x")
        sweep.fromValue = -80.0
        sweep.toValue = Double(totalW + 80.0)
        sweep.duration = duration
        sweep.repeatCount = .infinity
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        qiShimmerLayer.add(sweep, forKey: "qiShimmerSweep")
    }

    private func stopQiShimmer() {
        qiShimmerLayer.removeAllAnimations()
        qiShimmerLayer.opacity = 0.0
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
            effectView.layer?.borderColor = AtelierTheme.goldBright.withAlphaComponent(0.92).cgColor
            effectView.layer?.borderWidth = 1.5
        } else {
            effectView.state = .active
            emeraldGradient.opacity = 0.96
            effectView.layer?.borderColor = AtelierTheme.goldBright.withAlphaComponent(0.78).cgColor
            effectView.layer?.borderWidth = 1.25
        }
    }

    private func syncLayerFrames(width: CGFloat) {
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

    private func measuredRightWidth(for text: String) -> CGFloat {
        let font = textLabel.font ?? NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .medium)
        let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 10
        return max(Self.minRightWidth, min(Self.maxRightWidth, measured))
    }

    private func animateWidthIfNeeded(for text: String) {
        let targetWidth = measuredRightWidth(for: text)
        guard abs(targetWidth - currentRightWidth) > 2 else { return }
        currentRightWidth = targetWidth

        let targetFrame = centeredFrame(forRightWidth: targetWidth)
        syncLayerFrames(width: targetFrame.width)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.resizeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(targetFrame, display: true)
        }
    }

    private static func totalWidth(forRightWidth rightWidth: CGFloat) -> CGFloat {
        leftPadding + badgeWidth + sectionSpacing + dividerWidth + sectionSpacing +
        WaveformView.preferredSize.width + sectionSpacing + dividerWidth + sectionSpacing +
        rightWidth + rightPadding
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

    private func centeredFrame(forRightWidth rightWidth: CGFloat) -> NSRect {
        let width = Self.totalWidth(forRightWidth: rightWidth)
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
