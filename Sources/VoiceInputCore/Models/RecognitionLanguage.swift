import Foundation

public enum RecognitionLanguage: String, CaseIterable, Codable, Sendable {
    case auto = "auto"
    case chinese = "zh-CN"
    case chineseTraditional = "zh-TW"
    case english = "en-US"
    case japanese = "ja-JP"
    case korean = "ko-KR"
    case french = "fr-FR"

    public static let defaultLanguage: RecognitionLanguage = .auto

    /// Concrete locale used by Apple Speech (`SFSpeechRecognizer`), which requires a single locale.
    /// When `.auto` is selected, resolves to the system's preferred supported language (defaulting to zh-CN).
    public var locale: Locale {
        switch self {
        case .auto:
            return Self.preferredAppleLocale()
        case .english:
            return PersonalVoiceProfileStore.shared.accent.englishLocaleOverride ?? Locale(identifier: rawValue)
        default:
            return Locale(identifier: rawValue)
        }
    }

    /// ISO-639-1 language code for Whisper / Cloud Multilingual ASR. `nil` means full auto-detection.
    public var whisperLanguageCode: String? {
        switch self {
        case .auto: return nil
        case .chinese, .chineseTraditional: return "zh"
        case .english: return "en"
        case .japanese: return "ja"
        case .korean: return "ko"
        case .french: return "fr"
        }
    }

    public var displayName: String {
        switch self {
        case .auto:
            return "Auto-Detect (Multilingual)"
        case .chinese:
            return "简体中文 (Simplified Chinese)"
        case .chineseTraditional:
            return "繁體中文 (Traditional Chinese)"
        case .english:
            return "English"
        case .japanese:
            return "日本語 (Japanese)"
        case .korean:
            return "한국어 (Korean)"
        case .french:
            return "Français (French)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .auto: return "Auto"
        case .chinese: return "简体中文"
        case .chineseTraditional: return "繁體中文"
        case .english: return "EN"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .french: return "FR"
        }
    }

    /// Preserves Traditional Chinese (`zh-Hant`/`zh-TW`/`zh-HK`) instead of folding into `zh-CN` (DATA-P2-05, I5-IMPL-P2-01).
    public static func preferredAppleLocale(preferredLanguages: [String] = Locale.preferredLanguages) -> Locale {
        for preferred in preferredLanguages {
            let lower = preferred.lowercased()
            if lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") || lower.hasPrefix("zh-hant-hk") || lower.hasPrefix("zh-hant-mo") {
                return Locale(identifier: "zh-HK")
            }
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") {
                return Locale(identifier: "zh-TW")
            }
            if lower.hasPrefix("zh") { return Locale(identifier: "zh-CN") }
            if lower.hasPrefix("ja") { return Locale(identifier: "ja-JP") }
            if lower.hasPrefix("ko") { return Locale(identifier: "ko-KR") }
            if lower.hasPrefix("fr") { return Locale(identifier: "fr-FR") }
            if lower.hasPrefix("en") { return Locale(identifier: "en-US") }
        }
        return Locale(identifier: "zh-CN")
    }
}

/// Optional target language to automatically translate/convert dictated text into via LLM.
/// Default `.sameAsSpoken` preserves whatever language(s) the user spoke.
public enum TargetOutputLanguage: String, CaseIterable, Codable, Sendable {
    case sameAsSpoken = "same"
    case chinese = "zh-CN"
    case chineseTraditional = "zh-TW"
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case french = "fr"

    public static let defaultTarget: TargetOutputLanguage = .sameAsSpoken

    public var localizedLabel: String {
        switch self {
        case .sameAsSpoken: return L10n.t("target_lang_same")
        case .chinese: return L10n.t("rec_lang_zh")
        case .chineseTraditional: return L10n.t("rec_lang_zh_tw")
        case .english: return L10n.t("rec_lang_en")
        case .japanese: return L10n.t("rec_lang_ja")
        case .korean: return L10n.t("rec_lang_ko")
        case .french: return L10n.t("rec_lang_fr")
        }
    }

    public var llmLanguageDescription: String? {
        switch self {
        case .sameAsSpoken: return nil
        case .chinese: return "Simplified Chinese (简体中文)"
        case .chineseTraditional: return "Traditional Chinese (繁體中文)"
        case .english: return "English"
        case .japanese: return "Japanese (日本語)"
        case .korean: return "Korean (한국어)"
        case .french: return "French (Français)"
        }
    }
}
