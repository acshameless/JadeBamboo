import Foundation

public enum ASREngine: String, CaseIterable, Codable, Sendable {
    case appleSpeech = "appleSpeech"
    case localWhisper = "localWhisper"
    case localQwen3 = "localQwen3"
    case whisperAPI = "whisperAPI"

    public static let defaultEngine: ASREngine = .appleSpeech

    public var displayName: String {
        switch self {
        case .appleSpeech: return "Apple Speech (Built-in)"
        case .localWhisper: return "Local Offline Whisper (On-Device)"
        case .localQwen3: return "Local Qwen3-ASR (Apple Silicon MLX)"
        case .whisperAPI: return "Cloud Multilingual ASR (API)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .appleSpeech: return "Apple Speech"
        case .localWhisper: return "Local Whisper"
        case .localQwen3: return "Qwen3 MLX"
        case .whisperAPI: return "Cloud ASR"
        }
    }
}

public struct ASRConfiguration: Equatable, Sendable {
    public let baseURL: String
    public let apiKey: String
    public let model: String

    public init(baseURL: String, apiKey: String, model: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
    }
}

public enum ASRProviderPreset: Int, CaseIterable {
    case groq = 0
    case dashScope = 1
    case siliconFlow = 2
    case openAI = 3
    case localWhisper = 4
    case custom = 5

    public var title: String {
        switch self {
        case .groq: return "Groq (Whisper Large v3 Turbo · Fastest)"
        case .dashScope: return "Alibaba DashScope (Qwen3-ASR · Multilingual CJK+EN+JA+KO)"
        case .siliconFlow: return "SiliconFlow (SenseVoiceSmall · China Low-Latency)"
        case .openAI: return "OpenAI (GPT-4o Transcribe / Whisper)"
        case .localWhisper: return "Local / LAN Whisper Server (局域网算力节点)"
        case .custom: return "Custom (OpenAI Compatible)"
        }
    }

    public var baseURL: String? {
        switch self {
        case .groq: return "https://api.groq.com/openai/v1"
        case .dashScope: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .siliconFlow: return "https://api.siliconflow.cn/v1"
        case .openAI: return "https://api.openai.com/v1"
        case .localWhisper: return "http://localhost:8080/v1"
        case .custom: return nil
        }
    }

    public var suggestedModels: [String] {
        switch self {
        case .groq: return ["whisper-large-v3-turbo", "whisper-large-v3"]
        // ASR-P1-9: Removed paraformer-v2 because DashScope's OpenAI-compatible endpoint only serves qwen3-asr-* via chat/completions.
        case .dashScope: return ["qwen3-asr-flash"]
        case .siliconFlow: return ["FunAudioLLM/SenseVoiceSmall", "TeleAI/TeleSpeechASR"]
        case .openAI: return ["gpt-4o-transcribe", "gpt-4o-mini-transcribe", "whisper-1"]
        case .localWhisper: return ["whisper-1", "large-v3-turbo"]
        case .custom: return ["whisper-large-v3-turbo"]
        }
    }

    /// Parses host strictly via URLComponents rather than substring matching (ASR-P2-06).
    public static func detect(from baseURL: String) -> ASRProviderPreset {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            return .custom
        }
        if host == "api.groq.com" { return .groq }
        if host == "dashscope.aliyuncs.com" || host.hasSuffix(".dashscope.aliyuncs.com") { return .dashScope }
        if host == "api.siliconflow.cn" { return .siliconFlow }
        if host == "api.openai.com" { return .openAI }
        if LANASRDiscoveryService.isPrivateOrLoopbackHost(host) || host.hasSuffix(".local") {
            return .localWhisper
        }
        return .custom
    }
}

/// Selectable model mirror source so users in China (ModelScope / HF-Mirror) and global users (Hugging Face)
/// can download local Whisper weights at full speed.
public enum ModelDownloadSource: String, CaseIterable, Codable, Sendable {
    case modelScope = "modelScope"
    case hfMirror = "hfMirror"
    case huggingFace = "huggingFace"

    public static var defaultSource: ModelDownloadSource {
        defaultSource(
            regionCode: Locale.current.region?.identifier,
            preferredLanguage: Locale.preferredLanguages.first
        )
    }

    /// Parameterized selector for deterministic CI testing (I5-QA-P3-07).
    public static func defaultSource(regionCode: String?, preferredLanguage: String?) -> ModelDownloadSource {
        let preferred = preferredLanguage?.lowercased() ?? ""
        let region = regionCode?.uppercased() ?? ""
        if region == "CN" || preferred.hasPrefix("zh-hans") || preferred.hasPrefix("zh-cn") {
            return .modelScope
        }
        return .huggingFace
    }

    public var displayName: String {
        switch self {
        case .modelScope: return "ModelScope (魔搭社区 · 中国高速)"
        case .hfMirror: return "HF-Mirror (中国镜像)"
        case .huggingFace: return "Hugging Face (Global)"
        }
    }

    public var fallbackSources: [ModelDownloadSource] {
        switch self {
        case .modelScope: return [.hfMirror, .huggingFace]
        case .hfMirror: return [.modelScope, .huggingFace]
        case .huggingFace: return [.hfMirror, .modelScope]
        }
    }
}

/// Curated on-device GGML Whisper models downloadable directly from Settings.
public struct LocalWhisperModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let filename: String
    public let sizeDescription: String
    public let detailDescription: String
    public let expectedMinBytes: Int64
    public let expectedSHA256: String

    public init(
        id: String,
        displayName: String,
        filename: String,
        sizeDescription: String,
        detailDescription: String,
        expectedMinBytes: Int64,
        expectedSHA256: String = ""
    ) {
        self.id = id
        self.displayName = displayName
        self.filename = filename
        self.sizeDescription = sizeDescription
        self.detailDescription = detailDescription
        self.expectedMinBytes = expectedMinBytes
        self.expectedSHA256 = expectedSHA256
    }

    public var modelScopeURL: URL {
        URL(string: "https://modelscope.cn/models/iceCream2025/whisper.cpp/resolve/master/\(filename)")!
    }

    public var huggingFaceURL: URL {
        URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(filename)")!
    }

    public var mirrorURL: URL {
        URL(string: "https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/\(filename)")!
    }

    public func downloadURL(for source: ModelDownloadSource) -> URL {
        switch source {
        case .modelScope: return modelScopeURL
        case .hfMirror: return mirrorURL
        case .huggingFace: return huggingFaceURL
        }
    }

    public static let catalog: [LocalWhisperModel] = [
        LocalWhisperModel(
            id: "large-v3-turbo-q5_0",
            displayName: "Whisper Large v3 Turbo (Q5)",
            filename: "ggml-large-v3-turbo-q5_0.bin",
            sizeDescription: "547 MB",
            detailDescription: "Recommended · Best speed & accuracy balance (ZH / EN / JA / KO / FR)",
            expectedMinBytes: 500_000_000,
            expectedSHA256: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"
        ),
        LocalWhisperModel(
            id: "small-q5_1",
            displayName: "Whisper Small (Q5)",
            filename: "ggml-small-q5_1.bin",
            sizeDescription: "190 MB",
            detailDescription: "Ultra-Fast & Lightweight · Low RAM footprint for older Macs",
            expectedMinBytes: 170_000_000,
            expectedSHA256: "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb"
        ),
        LocalWhisperModel(
            id: "large-v3-q5_0",
            displayName: "Whisper Large v3 (Q5)",
            filename: "ggml-large-v3-q5_0.bin",
            sizeDescription: "1.08 GB",
            detailDescription: "Maximum Multilingual Accuracy · Best for heavy accents & complex terms",
            expectedMinBytes: 980_000_000,
            expectedSHA256: "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1"
        )
    ]

    public static func find(id: String) -> LocalWhisperModel {
        catalog.first(where: { $0.id == id }) ?? catalog[0]
    }
}
