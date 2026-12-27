import Foundation

/// Single-frame speech activity decision produced by `SpeechActivityDetector`.
public struct SpeechActivityDecision: Equatable, Sendable {
    public let isSpeech: Bool
    public let probability: Float
    public let backend: String
}

/// Narrow VAD protocol isolating neural (Silero ONNX) vs Schmitt-hysteresis RMS backends.
public protocol SpeechActivityDetector: AnyObject, Sendable {
    var backendName: String { get }
    func processFrame(samples16k: UnsafeBufferPointer<Int16>) -> SpeechActivityDecision
    func reset()
}

/// Dual-threshold Schmitt-hysteresis VAD with speech hangover frames.
/// High threshold prevents keyboard/fan false triggers; low threshold + hangover preserves quiet syllable endings.
public final class SchmittHysteresisVAD: SpeechActivityDetector, @unchecked Sendable {
    public let backendName = "schmitt-rms"

    private let enterRMS: Double
    private let exitRMS: Double
    private let hangoverFrames: Int

    private let lock = NSLock()
    private var inSpeech = false
    private var remainingHangover = 0

    public init(enterRMS: Double = 140.0, exitRMS: Double = 70.0, hangoverFrames: Int = 8) {
        self.enterRMS = enterRMS
        self.exitRMS = exitRMS
        self.hangoverFrames = hangoverFrames
    }

    public func processFrame(samples16k: UnsafeBufferPointer<Int16>) -> SpeechActivityDecision {
        guard !samples16k.isEmpty else {
            return SpeechActivityDecision(isSpeech: false, probability: 0, backend: backendName)
        }

        var sumSq: Double = 0
        for s in samples16k {
            let v = Double(s)
            sumSq += v * v
        }
        let rms = sqrt(sumSq / Double(samples16k.count))
        let prob = Float(min(1.0, max(0.0, rms / (enterRMS * 2.5))))

        lock.lock()
        defer { lock.unlock() }
        if inSpeech {
            if rms >= exitRMS {
                remainingHangover = hangoverFrames
                return SpeechActivityDecision(isSpeech: true, probability: max(prob, 0.55), backend: backendName)
            } else if remainingHangover > 0 {
                remainingHangover -= 1
                return SpeechActivityDecision(isSpeech: true, probability: max(prob, 0.40), backend: backendName)
            } else {
                inSpeech = false
                return SpeechActivityDecision(isSpeech: false, probability: prob, backend: backendName)
            }
        } else {
            if rms >= enterRMS {
                inSpeech = true
                remainingHangover = hangoverFrames
                return SpeechActivityDecision(isSpeech: true, probability: max(prob, 0.70), backend: backendName)
            }
            return SpeechActivityDecision(isSpeech: false, probability: prob, backend: backendName)
        }
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        inSpeech = false
        remainingHangover = 0
    }
}
