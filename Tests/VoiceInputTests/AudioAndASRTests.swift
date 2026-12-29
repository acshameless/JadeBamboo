import Foundation
import XCTest
@testable import VoiceInputCore

final class AudioAndASRTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var secretStore: InMemorySecretStore!

    override func setUp() {
        super.setUp()
        suiteName = "com.voiceinput.tests.audio.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        secretStore = InMemorySecretStore()
    }

    override func tearDown() {
        MockURLProtocol.handler = nil
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        secretStore = nil
        super.tearDown()
    }

    // MARK: Waveform, RMS & Speech Enhancement

    func testWaveformEnvelopeAttackReleaseAndBarWeights() {
        XCTAssertEqual(WaveformEnvelope.barWeights, [0.5, 0.8, 1.0, 0.75, 0.55])
        XCTAssertEqual(WaveformEnvelope.attackRate, 0.40, accuracy: 1e-9)
        XCTAssertEqual(WaveformEnvelope.releaseRate, 0.15, accuracy: 1e-9)

        var env = WaveformEnvelope()
        XCTAssertEqual(env.update(targetLevel: 1.0), 0.40, accuracy: 1e-9)
        XCTAssertEqual(env.update(targetLevel: 0.0), 0.34, accuracy: 1e-9)

        let bars = env.barLevels(jitterGenerator: { 0.0 })
        XCTAssertEqual(bars.count, 5)
        for (idx, weight) in WaveformEnvelope.barWeights.enumerated() {
            XCTAssertEqual(bars[idx], 0.34 * weight, accuracy: 1e-9)
        }

        let jittered = env.barLevels()
        for (idx, weight) in WaveformEnvelope.barWeights.enumerated() {
            let expected = 0.34 * weight
            XCTAssertLessThanOrEqual(abs(jittered[idx] - expected), 0.04 + 1e-9)
        }
    }

    func testRMSNormalizationAndSpeechEnhancement() {
        let quiet = SpeechRecognizerService.normalizeRMS(0.001)
        let normal = SpeechRecognizerService.normalizeRMS(0.05)
        let loud = SpeechRecognizerService.normalizeRMS(0.3)

        XCTAssertLessThan(quiet, normal)
        XCTAssertLessThan(normal, loud)
        XCTAssertGreaterThanOrEqual(quiet, 0.0)
        XCTAssertLessThanOrEqual(loud, 1.0)

        let quietWithDC: [Int16] = (0..<3_200).map { i in
            let t = Double(i) / 16_000.0
            return Int16(3000.0 + sin(2 * .pi * 440.0 * t) * 400.0)
        }
        let enhanced = FastPCMAudioRecorder.enhanceSpeechForASR(samples: quietWithDC, sampleRate: 16_000)
        XCTAssertEqual(enhanced.count, quietWithDC.count)
        let meanAfter = abs(enhanced.map(Double.init).reduce(0, +) / Double(enhanced.count))
        XCTAssertLessThan(meanAfter, 150.0)
        let peakAfter = enhanced.map { abs(Int($0)) }.max() ?? 0
        XCTAssertGreaterThan(peakAfter, 1000)
        XCTAssertLessThanOrEqual(peakAfter, 32_767)
    }

    // MARK: VAD, Pause Splitting & Speaker Voiceprint

    func testVADSilenceTrimmingAndPauseSplittingWithShortestPauseMerge() {
        let silence = Array(repeating: Int16(0), count: 8_000)
        let speech = (0..<4_800).map { Int16(sin(Double($0) * 0.1) * 4000.0) }
        let combined = silence + speech + silence
        let trimmed = FastPCMAudioRecorder.trimSilence(samples: combined, sampleRate: 16_000)

        XCTAssertGreaterThan(trimmed.count, speech.count)
        XCTAssertLessThan(trimmed.count, combined.count)
        XCTAssertTrue(FastPCMAudioRecorder.trimSilence(samples: silence, sampleRate: 16_000).isEmpty)

        // Two clauses
        let clause1 = (0..<6_400).map { Int16(sin(Double($0) * 0.1) * 4000.0) }
        let pause = Array(repeating: Int16(0), count: 6_400)
        let clause2 = (0..<6_400).map { Int16(sin(Double($0) * 0.12) * 4000.0) }
        let clauses = FastPCMAudioRecorder.splitByPauses(samples: clause1 + pause + clause2, sampleRate: 16_000)
        XCTAssertEqual(clauses.count, 2)

        // >maxClauses merges shortest pause pairs iteratively without dropping trailing speech
        var manyClauses: [Int16] = []
        for idx in 0..<8 {
            manyClauses.append(contentsOf: clause1)
            if idx < 7 {
                let gapLen = (idx % 2 == 0) ? 5_600 : 12_000
                manyClauses.append(contentsOf: Array(repeating: Int16(0), count: gapLen))
            }
        }
        let merged = FastPCMAudioRecorder.splitByPauses(samples: manyClauses, sampleRate: 16_000, maxClauses: 4)
        XCTAssertLessThanOrEqual(merged.count, 4)
        XCTAssertGreaterThanOrEqual(merged.count, 2)
        // Total samples preserved across merged clauses should stay close to original speech energy
        let mergedTotal = merged.reduce(0) { $0 + $1.count }
        XCTAssertGreaterThan(mergedTotal, clause1.count * 7)

        // Long dictation supports up to 300s (5 min) with 285s early warning
        XCTAssertEqual(FastPCMAudioRecorder.maxBufferedSamples, 16_000 * 300)
        XCTAssertEqual(FastPCMAudioRecorder.warningBufferedSamples, 16_000 * 285)
    }

    func testSchmittHysteresisVADPreservesQuietEnding() {
        let vad = SchmittHysteresisVAD(enterRMS: 200.0, exitRMS: 80.0, hangoverFrames: 2)
        let quietNoise = [Int16](repeating: 100, count: 320)
        let loudSpeech = [Int16](repeating: 500, count: 320)
        let softTail = [Int16](repeating: 100, count: 320)
        let silence = [Int16](repeating: 10, count: 320)

        XCTAssertFalse(quietNoise.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        XCTAssertTrue(loudSpeech.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        XCTAssertTrue(softTail.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        XCTAssertTrue(silence.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        XCTAssertTrue(silence.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        XCTAssertFalse(silence.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
    }

    func testSpeakerVoiceprintExtractionFilteringAndEnrollment() {
        let primaryA: [Int16] = (0..<8_000).map { i in
            let t = Double(i) / 16_000.0
            let s = 0.55 * sin(2 * .pi * 180 * t) + 0.30 * sin(2 * .pi * 360 * t) + 0.15 * sin(2 * .pi * 540 * t)
            return Int16(s * 9000.0)
        }
        let primaryB: [Int16] = (0..<8_000).map { i in
            let t = Double(i) / 16_000.0
            let s = 0.52 * sin(2 * .pi * 185 * t) + 0.32 * sin(2 * .pi * 370 * t) + 0.16 * sin(2 * .pi * 555 * t)
            return Int16(s * 8500.0)
        }
        let interrupter: [Int16] = (0..<8_000).map { i in
            let t = Double(i) / 16_000.0
            let s = 0.6 * sin(2 * .pi * 1200 * t) + 0.4 * sin(2 * .pi * 2400 * t)
            return Int16(s * 6000.0)
        }

        let vecA = SpeakerVoiceprintFilter.extractVector(from: primaryA)
        let vecB = SpeakerVoiceprintFilter.extractVector(from: primaryB)
        let vecOther = SpeakerVoiceprintFilter.extractVector(from: interrupter)

        XCTAssertNotNil(vecA)
        XCTAssertNotNil(vecB)
        XCTAssertNotNil(vecOther)
        XCTAssertEqual(vecA?.count, SpeakerVoiceprintFilter.vectorDimension)

        let sameSim = SpeakerVoiceprintFilter.cosineSimilarity(vecA!, vecB!)
        let otherSim = SpeakerVoiceprintFilter.cosineSimilarity(vecA!, vecOther!)
        XCTAssertGreaterThan(sameSim, 0.85)
        XCTAssertLessThan(otherSim, sameSim - 0.25)

        let kept = SpeakerVoiceprintFilter.filterClauses([primaryB, interrupter], referenceVoiceprint: vecA!)
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(kept[0].count, primaryB.count)

        // Silence/unextractable clause cannot beat a scored clause in fail-open fallback
        let pureSilence = Array(repeating: Int16(0), count: 8_000)
        let keptFailOpen = SpeakerVoiceprintFilter.filterClauses([pureSilence, interrupter], referenceVoiceprint: vecA!)
        XCTAssertEqual(keptFailOpen.count, 1)

        // Profile requires 3 samples before activating enrolledVoiceprint
        let profile = PersonalVoiceProfileStore(defaults: defaults)
        XCTAssertNil(profile.enrolledVoiceprint)
        profile.enrollVoiceprint(from: primaryA)
        profile.enrollVoiceprint(from: primaryB)
        XCTAssertNil(profile.enrolledVoiceprint)
        profile.enrollVoiceprint(from: primaryA)
        XCTAssertNotNil(profile.enrolledVoiceprint)
        XCTAssertEqual(profile.voiceprintSamplesCount, 3)
        XCTAssertEqual(DetectedTone.infer(text: "这个可以吗？", peakRMS: 0.3), .inquisitive)
        XCTAssertEqual(DetectedTone.infer(text: "太棒了！", peakRMS: 0.8), .energetic)
    }

    // MARK: Whisper WAV, Cloud HTTP, DashScope & Local Catalog

    func testWhisperWAVEncodingAndMultipartPayload() {
        let samples: [Int16] = [0, 1000, -1000, 32767, -32768]
        let wav = WhisperTranscriptionService.encodeWAV(samples: samples, sampleRate: 16_000)

        XCTAssertEqual(wav.count, 44 + samples.count * 2)
        XCTAssertEqual(String(data: wav.subdata(in: 0..<4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
        XCTAssertEqual(String(data: wav.subdata(in: 36..<40), encoding: .ascii), "data")

        let body = WhisperTranscriptionService.buildMultipartBody(
            wavData: wav,
            model: "whisper-large-v3-turbo",
            boundary: "TestBoundary"
        )
        let bodyPrefix = String(data: body.prefix(300), encoding: .utf8) ?? ""
        XCTAssertTrue(bodyPrefix.contains("name=\"model\"\r\n\r\nwhisper-large-v3-turbo"))
        XCTAssertTrue(bodyPrefix.contains("name=\"response_format\"\r\n\r\njson"))
        XCTAssertTrue(bodyPrefix.contains("filename=\"audio.wav\""))
    }

    func testWhisperTranscriptionURLValidationAndPresetDetection() throws {
        let groqURL = try WhisperTranscriptionService.validatedTranscriptionURL(baseURL: "https://api.groq.com/openai/v1")
        XCTAssertEqual(groqURL.absoluteString, "https://api.groq.com/openai/v1/audio/transcriptions")

        let localURL = try WhisperTranscriptionService.validatedTranscriptionURL(baseURL: "http://127.0.0.1:8080/v1")
        XCTAssertEqual(localURL.absoluteString, "http://127.0.0.1:8080/v1/audio/transcriptions")

        XCTAssertThrowsError(
            try WhisperTranscriptionService.validatedTranscriptionURL(baseURL: "http://remote.example.com/v1")
        ) { error in
            XCTAssertEqual(error as? WhisperASRError, .insecureBaseURL)
        }

        XCTAssertEqual(ASRProviderPreset.detect(from: "https://api.groq.com/openai/v1"), .groq)
        XCTAssertEqual(ASRProviderPreset.detect(from: "https://dashscope.aliyuncs.com/compatible-mode/v1"), .dashScope)
        XCTAssertEqual(ASRProviderPreset.detect(from: "https://api.siliconflow.cn/v1"), .siliconFlow)
        XCTAssertEqual(ASRProviderPreset.detect(from: "https://api.openai.com/v1"), .openAI)
        XCTAssertEqual(ASRProviderPreset.detect(from: "http://127.0.0.1:8080/v1"), .localWhisper)
    }

    func testWhisperTranscribeWAVHTTPContractAndDashScope() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        let service = WhisperTranscriptionService(settings: settings, session: session)

        // OpenAI-compatible multipart
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.absoluteString, "https://api.groq.com/openai/v1/audio/transcriptions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer gsk-test")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)

            let body = #"{"text":"我在用 VoiceInput，like とても便利だし 정말 좋아요!"}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }
        let wav = WhisperTranscriptionService.encodeWAV(samples: [0, 500, -500], sampleRate: 16_000)
        let transcript = try await service.transcribeWAV(
            wavData: wav,
            configuration: ASRConfiguration(baseURL: "https://api.groq.com/openai/v1", apiKey: "gsk-test", model: "whisper-large-v3-turbo")
        )
        XCTAssertEqual(transcript, "我在用 VoiceInput，like とても便利だし 정말 좋아요!")

        // DashScope Qwen3-ASR chat/completions input_audio contract + explicit language hint
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")
            let bodyStr = String(data: readHTTPBody(from: request), encoding: .utf8) ?? ""
            XCTAssertTrue(bodyStr.contains("\"input_audio\""))
            XCTAssertTrue(bodyStr.contains("data:audio/wav;base64,"))
            XCTAssertTrue(bodyStr.contains("\"asr_options\""))
            let responseJSON = #"{"choices":[{"message":{"content":"千问三语识别测试成功"}}]}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(responseJSON.utf8))
        }
        let dashText = try await service.transcribeWAV(
            wavData: wav,
            configuration: ASRConfiguration(baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", apiKey: "sk-dash", model: "qwen3-asr-flash"),
            languageCode: "zh"
        )
        XCTAssertEqual(dashText, "千问三语识别测试成功")
    }

    func testLocalWhisperCatalogExactBoundarySHA256AndHallucinationRepetitionCleaning() throws {
        XCTAssertEqual(LocalWhisperModel.catalog.count, 3)
        XCTAssertEqual(LocalWhisperModel.catalog.first?.id, "large-v3-turbo-q5_0")

        // Golden pinned 64-char SHA-256 hashes
        let expectedHashes: [String: String] = [
            "large-v3-turbo-q5_0": "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2",
            "small-q5_1": "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb",
            "large-v3-q5_0": "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1"
        ]
        for model in LocalWhisperModel.catalog {
            XCTAssertEqual(model.expectedSHA256.count, 64)
            XCTAssertEqual(model.expectedSHA256, expectedHashes[model.id])
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceinput-models-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = LocalASRModelManager(modelsDirectory: tempDir)
        let tinyModel = LocalWhisperModel(
            id: "tiny-test",
            displayName: "Tiny Test",
            filename: "ggml-tiny-test.bin",
            sizeDescription: "1 KB",
            detailDescription: "Test model",
            expectedMinBytes: 100
        )

        // Exact expectedMinBytes boundary (I5-QA-P2-01)
        let fileURL = manager.modelURL(for: tinyModel)
        try Data(repeating: 0xAB, count: 99).write(to: fileURL)
        XCTAssertFalse(manager.isInstalled(tinyModel))
        try Data(repeating: 0xAB, count: 100).write(to: fileURL)
        XCTAssertTrue(manager.isInstalled(tinyModel))
        try manager.deleteModel(tinyModel)
        XCTAssertFalse(manager.isInstalled(tinyModel))

        // Hallucination & repetition loop collapse
        XCTAssertEqual(LocalWhisperService.cleanTranscript("  [BLANK_AUDIO]  "), "")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("Thanks for watching!"), "")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("ご視聴ありがとうございました。"), "")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("[MUSIC] 你好"), "你好")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("Thank you.", isNearSilent: false), "Thank you.")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("Thank you.", isNearSilent: true), "")
        XCTAssertEqual(LocalWhisperService.collapseRepetitionLoops("谢谢大家谢谢大家谢谢大家谢谢大家"), "谢谢大家")
        XCTAssertEqual(LocalWhisperService.collapseRepetitionLoops("谢谢谢谢"), "谢谢谢谢")

        // Download source URLs
        let turbo = LocalWhisperModel.find(id: "large-v3-turbo-q5_0")
        XCTAssertEqual(
            turbo.downloadURL(for: .modelScope).absoluteString,
            "https://modelscope.cn/models/iceCream2025/whisper.cpp/resolve/master/ggml-large-v3-turbo-q5_0.bin"
        )
        XCTAssertEqual(
            turbo.downloadURL(for: .hfMirror).absoluteString,
            "https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin"
        )
        XCTAssertEqual(
            turbo.downloadURL(for: .huggingFace).absoluteString,
            "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin"
        )
    }

    func testCompositeSpeechRecognizerFallbackNotification() {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        // Cloud ASR selected without API key configured -> falls back to .appleSpeech
        settings.asrEngine = .whisperAPI
        let composite = CompositeSpeechRecognizer(settings: settings)
        XCTAssertEqual(composite.resolvedActiveEngine, .appleSpeech)
    }
}
