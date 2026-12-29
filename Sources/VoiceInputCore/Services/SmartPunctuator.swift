import Foundation

/// Zero-latency linguistic & pause-aware smart punctuator for Chinese, English, Japanese, Korean & French.
/// Infers commas at natural clause/pause boundaries and script-appropriate sentence-final punctuation
/// (`。`/`？`/`！` for ZH/JA, `.`/`?`/`!` for KO/EN/FR) when ASR output lacks punctuation.
public enum SmartPunctuator {
    private enum ScriptKind {
        case chinese
        case japanese
        case korean
        case latin
    }

    private static let terminalPunctuation = CharacterSet(charactersIn: "。？！.?!…；;：:")

    private static let chineseQuestionSuffixes = [
        "吗", "呢", "么", "对吧", "是吧", "好吗", "行吗", "可以吗", "对不对", "是不是",
        "有没有", "能不能", "好不好", "行不行", "懂了吗", "明白吗", "知道吗"
    ]

    private static let chineseQuestionKeywords = [
        "为什么", "怎么", "怎样", "什么", "哪里", "哪儿", "哪个", "多少", "几个", "几岁",
        "是不是", "能不能", "可不可以", "有没有", "是否", "难道", "到底"
    ]

    /// Declarative / embedded-clause frames where an interrogative word does not make the whole sentence a question.
    private static let chineseDeclarativeQuestionFrames = [
        "我知道", "不知道", "我明白", "不明白", "告诉我", "问我", "问了", "无论", "不管", "不论",
        "看看", "确认一下", "查一下", "了解一下", "决定", "记得", "忘了"
    ]

    private static let chineseExclamationSuffixes = [
        "太棒了", "太好了", "真厉害", "真不错", "太爽了", "太赞了", "天哪", "哇塞", "加油"
    ]

    private static let chinesePauseConnectors = [
        "也就是说", "还有就是", "就是说", "如果说", "比方说", "比如说", "不过呢",
        "然后", "但是", "不过", "所以", "另外", "而且", "其实", "同时", "最后", "总之"
    ]

    private static let japaneseQuestionSuffixes = [
        "でしょうか", "ですか", "ますか", "か", "かな", "かしら", "っけ"
    ]

    private static let koreanQuestionSuffixes = [
        "습니까", "입니까", "인가요", "할까요", "을까요", "ㄹ까요", "까요", "나요", "던가요",
        "어때요", "어때", "뭔가요", "뭐예요", "할까", "을까", "일까"
    ]

    private static let englishDirectQuestionPrefixes = [
        "what ", "what's ", "what’s ", "why ", "how ", "where ", "where's ", "where’s ",
        "when ", "who ", "who's ", "who’s ", "which ",
        "is ", "are ", "was ", "were ", "do ", "does ", "did ",
        "can ", "could ", "would ", "will ", "should ", "have ", "has "
    ]

    private static let englishNonQuestionPrefixes = [
        "have a ", "have an ", "have fun", "have some ", "have patience", "have faith", "have to ",
        "what a ", "what an ", "how nice", "how great", "how wonderful",
        "how to ", "what i ", "what we ", "what they ", "what he ", "what she ", "what you need ",
        "when i ", "when we ", "when they ", "when you ", "where i ", "where we ", "why i ", "why we "
    ]

    private static let frenchQuestionPrefixes = [
        "pourquoi ", "comment ", "où ", "quand ", "combien ",
        "est-ce que ", "est-ce qu'", "est-ce qu’",
        "qu'est-ce que ", "qu'est-ce qu'", "qu’est-ce que ", "qu’est-ce qu’",
        "quel ", "quelle ", "quels ", "quelles ", "qui est",
        "avez-vous ", "êtes-vous ", "pouvez-vous ", "voulez-vous ", "savez-vous ",
        "faut-il ", "y a-t-il ", "peut-on ", "as-tu ", "es-tu ", "peux-tu ", "veux-tu "
    ]

    public static func punctuate(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        var text = trimmed
        switch detectScript(trimmed) {
        case .chinese:
            text = replacePauseGaps(text, separator: "，")
            text = insertConnectorCommasInChinese(text)
            if let lastScalar = text.unicodeScalars.last, !terminalPunctuation.contains(lastScalar) {
                text += detectChineseTerminal(text)
            }

        case .japanese:
            text = replacePauseGaps(text, separator: "、")
            if let lastScalar = text.unicodeScalars.last, !terminalPunctuation.contains(lastScalar) {
                text += detectJapaneseTerminal(text)
            }

        case .korean:
            text = replacePauseGaps(text, separator: ", ")
            text = text.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
            if let lastScalar = text.unicodeScalars.last, !terminalPunctuation.contains(lastScalar) {
                text += detectKoreanTerminal(text)
            }

        case .latin:
            text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            if let lastScalar = text.unicodeScalars.last, !terminalPunctuation.contains(lastScalar) {
                text += detectLatinTerminal(text)
            }
        }

        return text
    }

    private static func detectScript(_ text: String) -> ScriptKind {
        var hasKana = false
        var hasHangul = false
        var hasHanzi = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) { // Hiragana + Katakana
                hasKana = true
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) { // Hangul
                hasHangul = true
            } else if (0x4E00...0x9FFF).contains(v) { // CJK Unified Ideographs
                hasHanzi = true
            }
        }
        if hasHangul { return .korean }
        if hasKana { return .japanese }
        if hasHanzi { return .chinese }
        return .latin
    }

    private static func replacePauseGaps(_ text: String, separator: String) -> String {
        let segments = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: CharacterSet.newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard segments.count > 1 else { return text }

        var output = ""
        for (idx, seg) in segments.enumerated() {
            output += seg
            if idx < segments.count - 1 {
                if let last = seg.unicodeScalars.last,
                   !terminalPunctuation.contains(last),
                   last != "，" && last != "," && last != "、" {
                    output += separator
                }
            }
        }
        return output
    }

    private static func insertConnectorCommasInChinese(_ text: String) -> String {
        guard text.count >= 14 else { return text }
        var result = text
        for connector in chinesePauseConnectors {
            var searchStart = result.startIndex
            while searchStart < result.endIndex,
                  let range = result.range(of: connector, range: searchStart..<result.endIndex) {
                let prefixCount = result.distance(from: result.startIndex, to: range.lowerBound)
                if prefixCount >= 5 {
                    let prevIdx = result.index(before: range.lowerBound)
                    let prevChar = result[prevIdx]
                    let alreadyPunctuated = "，。？！、；：,.?!;: \n".contains(prevChar)
                    if !alreadyPunctuated {
                        result.insert("，", at: range.lowerBound)
                        // Advance past the inserted comma + connector to avoid re-matching
                        let afterInserted = result.index(range.lowerBound, offsetBy: 1 + connector.count, limitedBy: result.endIndex) ?? result.endIndex
                        searchStart = afterInserted
                        continue
                    }
                }
                searchStart = range.upperBound
            }
        }
        return result
    }

    private static func detectChineseTerminal(_ text: String) -> String {
        if chineseQuestionSuffixes.contains(where: { text.hasSuffix($0) }) {
            return "？"
        }
        if chineseQuestionKeywords.contains(where: { text.contains($0) }) {
            // Avoid turning embedded/declarative statements ("我知道为什么这样做") into questions.
            if !chineseDeclarativeQuestionFrames.contains(where: { text.contains($0) }) {
                return "？"
            }
        }
        if chineseExclamationSuffixes.contains(where: { text.hasSuffix($0) }) {
            return "！"
        }
        return "。"
    }

    private static func detectJapaneseTerminal(_ text: String) -> String {
        if japaneseQuestionSuffixes.contains(where: { text.hasSuffix($0) }) {
            return "？"
        }
        return "。"
    }

    private static func detectKoreanTerminal(_ text: String) -> String {
        if koreanQuestionSuffixes.contains(where: { text.hasSuffix($0) }) {
            return "?"
        }
        return "."
    }

    private static func detectLatinTerminal(_ text: String) -> String {
        let lower = text.lowercased()
        if frenchQuestionPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return "?"
        }
        if englishNonQuestionPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return "."
        }
        if englishDirectQuestionPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return "?"
        }
        return "."
    }
}
