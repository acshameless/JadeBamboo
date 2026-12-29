import AppKit
import Foundation

/// Smooth envelope and bar-level calculator for the 5-bar real-time waveform.
public struct WaveformEnvelope {
    public static let barWeights: [Double] = [0.5, 0.8, 1.0, 0.75, 0.55]
    public static let attackRate: Double = 0.40
    public static let releaseRate: Double = 0.15
    public static let jitterRange: ClosedRange<Double> = -0.04...0.04

    public private(set) var smoothedLevel: Double = 0.0

    public init() {}

    /// Advances the envelope toward `targetLevel` (clamped to 0...1) using
    /// 40% attack when rising and 15% release when falling.
    @discardableResult
    public mutating func update(targetLevel: Double) -> Double {
        let clamped = max(0.0, min(1.0, targetLevel))
        let alpha = clamped > smoothedLevel ? Self.attackRate : Self.releaseRate
        smoothedLevel += (clamped - smoothedLevel) * alpha
        return smoothedLevel
    }

    /// Computes normalized [0.0, 1.0] heights for each of the 5 bars using
    /// the configured weights and ±4% per-bar jitter.
    public func barLevels(jitterGenerator: () -> Double = { Double.random(in: WaveformEnvelope.jitterRange) }) -> [Double] {
        Self.barWeights.map { weight in
            let weighted = smoothedLevel * weight
            let jitter = jitterGenerator()
            return max(0.0, min(1.0, weighted + jitter))
        }
    }

    public mutating func reset() {
        smoothedLevel = 0.0
    }
}

/// 72×32px 5-bar real-time audio RMS bamboo waveform view.
public final class WaveformView: NSView {
    public enum Mode {
        case recording
        case refining
    }

    public static let preferredSize = NSSize(width: 82, height: 36)

    /// Five-pillar embossed golden bamboo slices cached once per process; falls back to gold gradient in unit tests.
    private static let goldIvoryTop = NSColor(srgbRed: 248/255, green: 238/255, blue: 210/255, alpha: 1.0)
    private static let goldIvoryMid = NSColor(srgbRed: 229/255, green: 200/255, blue: 129/255, alpha: 1.0)
    private static let goldIvoryBot = NSColor(srgbRed: 184/255, green: 145/255, blue: 70/255, alpha: 1.0)
    private static let goldBorder   = NSColor(srgbRed: 235/255, green: 207/255, blue: 140/255, alpha: 0.95)

    private static let cachedHeroBarImages: [Int: CGImage] = {
        var result: [Int: CGImage] = [:]
        for idx in 1...5 {
            let name = "bar_\(idx)"
            let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Bars")
                ?? Bundle.main.url(forResource: name, withExtension: "png")
            if let url, let img = NSImage(contentsOf: url) {
                var rect = CGRect(origin: .zero, size: img.size)
                if let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                    result[idx] = cg
                }
            }
        }
        return result
    }()

    private var envelope = WaveformEnvelope()
    private var currentInputRMS: Double = 0.0
    private var isClipping = false
    private var mode: Mode = .recording
    private var displayTimer: Timer?
    private var barLayers: [CALayer] = []
    private var recordingPhase: Double = 0.0
    private var refiningPhase: Double = 0.0

    private let barCount = 5
    private let barWidth: CGFloat = 10.0
    private let barSpacing: CGFloat = 5.0
    private let minBarHeight: CGFloat = 7.0
    private let maxBarHeight: CGFloat = 34.0

    private var currentAlpha: CGFloat = 0.92

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayers()
    }

    public override var intrinsicContentSize: NSSize {
        Self.preferredSize
    }

    public override func layout() {
        super.layout()
        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing
        let startX = (bounds.width - totalWidth) / 2.0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in barLayers.enumerated() {
            let x = startX + CGFloat(i) * (barWidth + barSpacing)
            let h = bar.frame.height > 0 ? bar.frame.height : minBarHeight
            let y = (bounds.height - h) / 2.0
            bar.frame = CGRect(x: x, y: y, width: barWidth, height: h)
        }
        CATransaction.commit()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBarColors(alpha: currentAlpha)
    }

    private func setupLayers() {
        wantsLayer = true
        layer?.masksToBounds = false

        let w = bounds.width > 0 ? bounds.width : Self.preferredSize.width
        let h = bounds.height > 0 ? bounds.height : Self.preferredSize.height
        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing
        let startX = (w - totalWidth) / 2.0

        for i in 0..<barCount {
            let x = startX + CGFloat(i) * (barWidth + barSpacing)
            let y = (h - minBarHeight) / 2.0
            let frame = CGRect(x: x, y: y, width: barWidth, height: minBarHeight)

            if let cgImg = Self.cachedHeroBarImages[i + 1] {
                let bar = CALayer()
                bar.frame = frame
                bar.contents = cgImg
                bar.contentsGravity = .resize
                bar.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
                bar.cornerRadius = 2.0
                bar.masksToBounds = true
                layer?.addSublayer(bar)
                barLayers.append(bar)
            } else {
                let bar = CAGradientLayer()
                bar.cornerRadius = 2.0
                bar.colors = [
                    Self.goldIvoryTop.cgColor,
                    Self.goldIvoryMid.cgColor,
                    Self.goldIvoryBot.cgColor
                ]
                bar.locations = [0.0, 0.52, 1.0]
                bar.startPoint = CGPoint(x: 0.5, y: 1.0)
                bar.endPoint = CGPoint(x: 0.5, y: 0.0)
                bar.borderWidth = 0.85
                bar.borderColor = Self.goldBorder.cgColor
                bar.frame = frame
                layer?.addSublayer(bar)
                barLayers.append(bar)
            }
        }
        updateBarColors(alpha: currentAlpha)
    }

    public func setClipping(_ clipping: Bool) {
        isClipping = clipping
    }

    public func startAnimating() {
        stopAnimating()
        mode = .recording
        currentInputRMS = 0.0
        isClipping = false
        envelope.reset()
        recordingPhase = 0.0
        refiningPhase = 0.0
        updateBarColors(alpha: 0.95)

        // 30 FPS halves GPU/CoreAnimation wakeups while keeping 5-bar envelope motion silky smooth
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        displayTimer = timer
    }

    public func stopAnimating() {
        displayTimer?.invalidate()
        displayTimer = nil
        currentInputRMS = 0.0
        isClipping = false
        envelope.reset()
        applyBarHeights(Array(repeating: minBarHeight, count: barCount), levels: Array(repeating: 0.0, count: barCount))
    }

    public func setAudioLevel(_ normalizedRMS: Double) {
        currentInputRMS = max(0.0, min(1.0, normalizedRMS))
    }

    public func setMode(_ newMode: Mode) {
        mode = newMode
        switch newMode {
        case .recording:
            updateBarColors(alpha: 0.96)
        case .refining:
            isClipping = false
            updateBarColors(alpha: 0.90)
        }
    }

    private func tick() {
        switch mode {
        case .recording:
            // Perceptual loudness boost so normal conversational speech drives rich, expressive pillar travel
            let boosted = currentInputRMS > 0.008 ? min(1.0, pow(currentInputRMS, 0.56) * 1.22) : 0.0
            let smoothed = envelope.update(targetLevel: boosted)
            recordingPhase += 0.24

            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let baseLevels = envelope.barLevels()
            let levels: [Double] = (0..<barCount).map { idx in
                let base = baseLevels[idx]
                if reduceMotion {
                    return max(0.10, base)
                }
                // Living subtle idle breath + organic traveling wave modulated by voice energy
                let wave = 0.5 + 0.5 * sin(recordingPhase - Double(idx) * 0.95)
                let idleBreath = 0.07 + 0.06 * wave
                let dynamicWave = smoothed * (0.20 + 0.26 * wave)
                return max(idleBreath, min(1.0, base * 0.92 + dynamicWave))
            }
            let heights = levels.map { level -> CGFloat in
                minBarHeight + CGFloat(level) * (maxBarHeight - minBarHeight)
            }
            applyBarHeights(heights, levels: levels)

        case .refining:
            // Respect Reduce Motion: hold calm static Five-Element center-high silhouette
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let levels = WaveformEnvelope.barWeights.map { $0 * 0.58 }
                let heights = levels.map { minBarHeight + CGFloat($0) * (maxBarHeight - minBarHeight) }
                applyBarHeights(heights, levels: levels)
                return
            }
            // 五行相生流转（金 → 木 → 水 → 火 → 土 依次亮起起伏）
            refiningPhase += 0.14
            let levels: [Double] = (0..<barCount).map { idx in
                let wave = 0.5 + 0.5 * sin(refiningPhase - Double(idx) * 0.85)
                return 0.18 + wave * 0.78
            }
            let heights = levels.map { minBarHeight + CGFloat($0) * (maxBarHeight - minBarHeight) }
            applyBarHeights(heights, levels: levels)
        }
    }

    private func applyBarHeights(_ heights: [CGFloat], levels: [Double]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let glowColor = isClipping ? AtelierTheme.statusRed.cgColor : Self.goldIvoryMid.cgColor
        for (index, bar) in barLayers.enumerated() where index < heights.count {
            let h = max(minBarHeight, min(maxBarHeight, heights[index]))
            let y = (bounds.height - h) / 2.0
            bar.frame = CGRect(x: bar.frame.origin.x, y: y, width: barWidth, height: h)

            let intensity = CGFloat(index < levels.count ? levels[index] : 0.0)
            bar.opacity = Float(0.72 + 0.28 * intensity)
            bar.shadowColor = glowColor
            bar.shadowOffset = .zero
            bar.shadowRadius = 1.8 + intensity * 4.5
            bar.shadowOpacity = Float(isClipping ? 0.85 : (0.18 + intensity * 0.55))
        }
        CATransaction.commit()
    }

    private func updateBarColors(alpha: CGFloat) {
        currentAlpha = alpha
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in barLayers {
            bar.opacity = Float(alpha)
            if bar is CAGradientLayer {
                bar.borderColor = Self.goldBorder.withAlphaComponent(alpha).cgColor
            }
        }
        CATransaction.commit()
    }
}
