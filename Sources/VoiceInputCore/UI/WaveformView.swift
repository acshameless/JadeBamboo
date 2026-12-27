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

/// 44×32px 5-bar real-time audio RMS waveform view.
public final class WaveformView: NSView {
    public enum Mode {
        case recording
        case refining
    }

    public static let preferredSize = NSSize(width: 58, height: 28)

    /// 五行灵根（金·木·水·火·土）色阶：温润典雅、与墨玉青竹底色高度契合
    private static let fiveElementColors: [NSColor] = [
        NSColor(srgbRed: 231/255, green: 201/255, blue: 131/255, alpha: 1.0), // 金 · Antique Gold
        NSColor(srgbRed: 52/255,  green: 211/255, blue: 153/255, alpha: 1.0), // 木 · Emerald Jade
        NSColor(srgbRed: 56/255,  green: 189/255, blue: 248/255, alpha: 1.0), // 水 · Spirit Azure
        NSColor(srgbRed: 251/255, green: 113/255, blue: 133/255, alpha: 1.0), // 火 · Vermilion Flame
        NSColor(srgbRed: 245/255, green: 158/255, blue: 11/255,  alpha: 1.0)  // 土 · Amber Ochre
    ]

    private var envelope = WaveformEnvelope()
    private var currentInputRMS: Double = 0.0
    private var mode: Mode = .recording
    private var displayTimer: Timer?
    private var barLayers: [CALayer] = []
    private var refiningPhase: Double = 0.0

    private let barCount = 5
    private let barWidth: CGFloat = 5.5
    private let barSpacing: CGFloat = 6.5
    private let minBarHeight: CGFloat = 5.5
    private let maxBarHeight: CGFloat = 26.0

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

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBarColors(alpha: currentAlpha)
    }

    private func setupLayers() {
        wantsLayer = true
        layer?.masksToBounds = false

        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing
        let startX = (Self.preferredSize.width - totalWidth) / 2.0

        for i in 0..<barCount {
            let bar = CALayer()
            bar.cornerRadius = barWidth / 2.0
            let x = startX + CGFloat(i) * (barWidth + barSpacing)
            let y = (Self.preferredSize.height - minBarHeight) / 2.0
            bar.frame = CGRect(x: x, y: y, width: barWidth, height: minBarHeight)
            layer?.addSublayer(bar)
            barLayers.append(bar)
        }
        updateBarColors(alpha: currentAlpha)
    }

    public func startAnimating() {
        stopAnimating()
        mode = .recording
        currentInputRMS = 0.0
        envelope.reset()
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
            updateBarColors(alpha: 0.90)
        }
    }

    private func tick() {
        switch mode {
        case .recording:
            envelope.update(targetLevel: currentInputRMS)
            let levels = envelope.barLevels()
            let heights = levels.map { level -> CGFloat in
                minBarHeight + CGFloat(level) * (maxBarHeight - minBarHeight)
            }
            applyBarHeights(heights, levels: levels)

        case .refining:
            // Respect Reduce Motion: hold calm static Five-Element center-high silhouette
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let levels = WaveformEnvelope.barWeights.map { $0 * 0.55 }
                let heights = levels.map { minBarHeight + CGFloat($0) * (maxBarHeight - minBarHeight) }
                applyBarHeights(heights, levels: levels)
                return
            }
            // 五行相生流转（金 → 木 → 水 → 火 → 土 依次亮起起伏）
            refiningPhase += 0.12
            let levels: [Double] = (0..<barCount).map { idx in
                let wave = 0.5 + 0.5 * sin(refiningPhase - Double(idx) * 0.85)
                return 0.16 + wave * 0.72
            }
            let heights = levels.map { minBarHeight + CGFloat($0) * (maxBarHeight - minBarHeight) }
            applyBarHeights(heights, levels: levels)
        }
    }

    private func applyBarHeights(_ heights: [CGFloat], levels: [Double]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in barLayers.enumerated() where index < heights.count {
            let h = max(minBarHeight, min(maxBarHeight, heights[index]))
            let y = (bounds.height - h) / 2.0
            bar.frame = CGRect(x: bar.frame.origin.x, y: y, width: barWidth, height: h)

            let color = Self.fiveElementColors[index % Self.fiveElementColors.count]
            let intensity = CGFloat(index < levels.count ? levels[index] : 0.0)
            bar.backgroundColor = color.withAlphaComponent(0.55 + 0.45 * intensity).cgColor
            bar.shadowColor = color.cgColor
            bar.shadowOffset = .zero
            bar.shadowRadius = 2.0 + intensity * 5.5
            bar.shadowOpacity = Float(0.22 + intensity * 0.72)
        }
        CATransaction.commit()
    }

    private func updateBarColors(alpha: CGFloat) {
        currentAlpha = alpha
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in barLayers.enumerated() {
            let color = Self.fiveElementColors[index % Self.fiveElementColors.count]
            bar.backgroundColor = color.withAlphaComponent(alpha).cgColor
            bar.shadowColor = color.cgColor
            bar.shadowOffset = .zero
            bar.shadowRadius = 3.5
            bar.shadowOpacity = 0.45
        }
        CATransaction.commit()
    }
}
