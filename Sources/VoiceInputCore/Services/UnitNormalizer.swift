import Foundation

/// Deterministic, zero-latency technical unit normalizer & literal span protector.
/// Converts spoken Chinese/mixed engineering quantities (e.g. "一百兆赫兹" → "100 MHz",
/// "两个G内存" → "2 GB 内存", "十到二十毫秒" → "10–20 ms", "百分之五" → "5%")
/// while strictly preserving 5G/5G-A radio terms, URLs, file paths, CLI commands,
/// backtick/quoted literals, and code identifiers.
public enum UnitNormalizer {
    private static let unitMap: [(spoken: String, symbol: String)] = [
        ("千兆比特每秒", "Gbps"),
        ("兆比特每秒", "Mbps"),
        ("千比特每秒", "kbps"),
        ("吉比特每秒", "Gbps"),
        ("比特每秒", "bps"),
        ("每秒比特", "bps"),
        ("吉字节每秒", "GB/s"),
        ("兆字节每秒", "MB/s"),
        ("千字节每秒", "KB/s"),
        ("字节每秒", "B/s"),
        ("帧每秒", "fps"),
        ("千兆赫兹", "GHz"),
        ("太赫兹", "THz"),
        ("吉赫兹", "GHz"),
        ("兆赫兹", "MHz"),
        ("千赫兹", "kHz"),
        ("分贝毫瓦", "dBm"),
        ("吉字节", "GB"),
        ("太字节", "TB"),
        ("兆字节", "MB"),
        ("千字节", "KB"),
        ("吉赫", "GHz"),
        ("兆赫", "MHz"),
        ("千赫", "kHz"),
        ("赫兹", "Hz"),
        ("毫秒", "ms"),
        ("微秒", "μs"),
        ("纳秒", "ns"),
        ("分贝", "dB"),
        ("千瓦", "kW"),
        ("毫瓦", "mW"),
        ("毫伏", "mV"),
        ("微伏", "μV"),
        ("毫安", "mA"),
        ("微安", "μA")
    ]

    private static let unitLookup: [String: String] = Dictionary(uniqueKeysWithValues: unitMap)

    private static let storageKeywords = ["内存", "显存", "硬盘", "存储", "空间", "容量", "流量", "文件", "磁盘", "RAM", "VRAM", "SSD"]
    // Note: intentionally exclude bare "A" so "8G RAM" / "16G Mac" are not falsely treated as 5G-A radio terms.
    private static let radioKeywords = ["频", "通信", "网络", "基站", "制式", "信号", "技术", "载波", "波段", "天线", "标准", "时代", "手机", "带宽", "宽带", "速率", "网速", "赫兹", "-A", "-a"]

    private static func compileRegex(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: [])
        } catch {
            preconditionFailure("UnitNormalizer invalid static regex '\(pattern)': \(error)")
        }
    }

    private static let literalSpanRegexes: [NSRegularExpression] = [
        // Backtick code spans or quoted literals
        "`[^`]+`",
        "\"[^\"]+\"",
        "“[^”]+”",
        "「[^」]+」",
        // URLs
        "https?://[^\\s，。！？；、]+",
        // Unix / Windows file paths
        "(?<![A-Za-z0-9_])(?:/[A-Za-z0-9._~-]+){2,}",
        "[A-Za-z]:\\\\[^\\s，。！？；、]+",
        // Common CLI commands + arguments up to punctuation
        "(?<![A-Za-z0-9_])(?:git|curl|docker|kubectl|npm|npx|pnpm|yarn|cargo|swift|swiftc|dotnet|python3?|pip3?|uv|node|go|make|gh|brew|pytest|sudo|chmod|rm|cp|mv|ls|cd|ssh|scp)\\s+[^，。！？；、\\n]+",
        // CLI flags (--flag or -f)
        "(?<!\\S)--?[A-Za-z][A-Za-z0-9_-]*"
    ].map(compileRegex)

    private static let unitPatternString: String = {
        unitMap.map { NSRegularExpression.escapedPattern(for: $0.spoken) }.joined(separator: "|")
    }()

    private static let cnNum = "[0-9零〇一二两三四五六七八九十百千万亿点.]"

    private static let rangeOrSingleUnitRegex: NSRegularExpression = compileRegex(
        "(?<![A-Za-z0-9_第几])(\(cnNum){1,18})(?:\\s*(?:到|至|~|～|-)\\s*(\(cnNum){1,18}))?\\s*(?:个\\s*)?(\(unitPatternString)|[Gg])(?![A-Za-z0-9_])"
    )

    private static let percentRegex: NSRegularExpression = compileRegex(
        "百分之(\(cnNum){1,14})"
    )

    private static let versionRegex: NSRegularExpression = compileRegex(
        "(?<![A-Za-z0-9_第几])([零〇一二三四五六七八九十百]+点[零〇一二三四五六七八九]+(?:点[零〇一二三四五六七八九]+)?)\\s*(版本|版)"
    )

    /// Returns protected UTF-16 ranges (`NSRange`) that must never be modified by normalizers or polishers.
    public static func literalSpans(in text: String) -> [NSRange] {
        guard !text.isEmpty else { return [] }
        let full = NSRange(location: 0, length: (text as NSString).length)
        var spans: [NSRange] = []
        for regex in literalSpanRegexes {
            for match in regex.matches(in: text, options: [], range: full) {
                spans.append(match.range)
            }
        }
        return spans
    }

    public static func normalize(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var result = text
        result = normalizePercentages(in: result)
        result = normalizeVersions(in: result)
        result = normalizeMeasurements(in: result)
        return result
    }

    private static func overlapsAny(_ range: NSRange, spans: [NSRange]) -> Bool {
        for span in spans {
            if NSIntersectionRange(range, span).length > 0 {
                return true
            }
        }
        return false
    }

    private static func normalizePercentages(in text: String) -> String {
        let ns = text as NSString
        let matches = percentRegex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        let protected = literalSpans(in: text)

        let mutable = NSMutableString(string: text)
        for match in matches.reversed() {
            if overlapsAny(match.range, spans: protected) { continue }
            let rawNum = ns.substring(with: match.range(at: 1))
            guard let formatted = parseChineseOrArabicNumber(rawNum) else { continue }
            mutable.replaceCharacters(in: match.range, with: "\(formatted)%")
        }
        return mutable as String
    }

    private static func normalizeVersions(in text: String) -> String {
        let ns = text as NSString
        let matches = versionRegex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        let protected = literalSpans(in: text)

        let mutable = NSMutableString(string: text)
        for match in matches.reversed() {
            if overlapsAny(match.range, spans: protected) { continue }
            let rawVer = ns.substring(with: match.range(at: 1))
            let suffix = ns.substring(with: match.range(at: 2))
            let parts = rawVer.split(separator: "点").map(String.init)
            let parsed = parts.compactMap { parseChineseOrArabicNumber($0) }
            guard parsed.count == parts.count else { continue }
            mutable.replaceCharacters(in: match.range, with: "\(parsed.joined(separator: ".")) \(suffix)")
        }
        return mutable as String
    }

    private static func normalizeMeasurements(in text: String) -> String {
        let ns = text as NSString
        let matches = rangeOrSingleUnitRegex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        let protected = literalSpans(in: text)

        let mutable = NSMutableString(string: text)
        for match in matches.reversed() {
            if overlapsAny(match.range, spans: protected) { continue }
            let firstRaw = ns.substring(with: match.range(at: 1))
            let secondRange = match.range(at: 2)
            let unitRaw = ns.substring(with: match.range(at: 3))

            guard let firstVal = parseChineseOrArabicNumber(firstRaw) else { continue }
            let secondVal: String?
            if secondRange.location != NSNotFound {
                let secondRaw = ns.substring(with: secondRange)
                guard let parsedSecond = parseChineseOrArabicNumber(secondRaw) else { continue }
                secondVal = parsedSecond
            } else {
                secondVal = nil
            }

            let resolvedSymbol: String
            if unitRaw == "G" || unitRaw == "g" {
                // Distinguish 5G/5G-A radio from "2个G内存" / "8G RAM" -> "2 GB 内存"
                let beforeStart = max(0, match.range.location - 12)
                let beforeCtx = ns.substring(with: NSRange(location: beforeStart, length: match.range.location - beforeStart))
                let afterEnd = min(ns.length, NSMaxRange(match.range) + 12)
                let afterCtx = ns.substring(with: NSRange(location: NSMaxRange(match.range), length: afterEnd - NSMaxRange(match.range)))
                let matchedStr = ns.substring(with: match.range)

                let looksRadio = radioKeywords.contains(where: { afterCtx.hasPrefix($0) || afterCtx.contains($0) || beforeCtx.contains($0) })
                let looksStorage = matchedStr.contains("个") || storageKeywords.contains(where: { beforeCtx.contains($0) || afterCtx.contains($0) })

                if looksRadio || !looksStorage {
                    continue
                }
                resolvedSymbol = "GB"
            } else if let found = unitLookup[unitRaw] {
                resolvedSymbol = found
            } else {
                continue
            }

            let replacement: String
            if let secondVal = secondVal {
                replacement = "\(firstVal)–\(secondVal) \(resolvedSymbol)"
            } else {
                replacement = "\(firstVal) \(resolvedSymbol)"
            }
            mutable.replaceCharacters(in: match.range, with: replacement)
        }
        return mutable as String
    }

    /// Parses standard Arabic or Chinese numerals (integers and decimals like "三点五", "一百", "两千四百").
    public static func parseChineseOrArabicNumber(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // Already Arabic digits / decimal
        if trimmed.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) {
            let dotCount = trimmed.filter { $0 == "." }.count
            guard dotCount <= 1, trimmed != "." else { return nil }
            return trimmed
        }

        // Handle decimal point ("点" or ".")
        let normalized = trimmed.replacingOccurrences(of: ".", with: "点")
        let parts = normalized.split(separator: "点", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2 else { return nil }

        guard let intVal = parseChineseInteger(parts[0]) else { return nil }
        if parts.count == 1 {
            return String(intVal)
        }

        let fracStr = parts[1]
        guard !fracStr.isEmpty else { return nil }
        var fracDigits = ""
        for ch in fracStr {
            guard let d = chineseDigit(ch) else { return nil }
            fracDigits.append(String(d))
        }
        return "\(intVal).\(fracDigits)"
    }

    private static func chineseDigit(_ ch: Character) -> Int? {
        switch ch {
        case "0", "零", "〇": return 0
        case "1", "一": return 1
        case "2", "二", "两": return 2
        case "3", "三": return 3
        case "4", "四": return 4
        case "5", "五": return 5
        case "6", "六": return 6
        case "7", "七": return 7
        case "8", "八": return 8
        case "9", "九": return 9
        default: return nil
        }
    }

    private static func parseChineseInteger(_ str: String) -> Int? {
        guard !str.isEmpty else { return nil }
        if str.allSatisfy({ $0.isASCII && $0.isNumber }) {
            return Int(str)
        }
        // Reject ambiguous colloquial approximations like "三四十" or "一二"
        let hasUnit = str.contains(where: { "十百千万亿".contains($0) })
        if !hasUnit {
            if str.count == 1, let d = chineseDigit(str.first!) {
                return d
            }
            return nil
        }

        var total = 0
        var section = 0
        var currentDigit = 0
        var hasCurrentDigit = false
        var sawZero = false

        for ch in str {
            if let d = chineseDigit(ch) {
                if d == 0 {
                    // Explicit placeholder zero (e.g. "一百零五", "一千零二十四"); reject repeated zeros or bare leading zero before unit.
                    if sawZero || hasCurrentDigit || (section == 0 && total == 0) {
                        return nil
                    }
                    sawZero = true
                    continue
                }
                if hasCurrentDigit {
                    // Reject two consecutive non-zero digits without a multiplier (e.g. "三四十")
                    return nil
                }
                currentDigit = d
                hasCurrentDigit = true
                sawZero = false
            } else {
                switch ch {
                case "十":
                    if sawZero && !hasCurrentDigit { return nil }
                    section += (hasCurrentDigit ? currentDigit : 1) * 10
                    currentDigit = 0
                    hasCurrentDigit = false
                    sawZero = false
                case "百":
                    if hasCurrentDigit {
                        guard currentDigit > 0 else { return nil }
                        section += currentDigit * 100
                    } else if !sawZero && section == 0 && total == 0 {
                        // Support bare "百" as in "百分之百" -> 100%
                        section += 100
                    } else {
                        return nil
                    }
                    currentDigit = 0
                    hasCurrentDigit = false
                    sawZero = false
                case "千":
                    guard hasCurrentDigit, currentDigit > 0 else { return nil }
                    section += currentDigit * 1000
                    currentDigit = 0
                    hasCurrentDigit = false
                    sawZero = false
                case "万":
                    section += hasCurrentDigit ? currentDigit : 0
                    guard section > 0 else { return nil }
                    total += section * 10_000
                    section = 0
                    currentDigit = 0
                    hasCurrentDigit = false
                    sawZero = false
                case "亿":
                    section += hasCurrentDigit ? currentDigit : 0
                    guard section > 0 else { return nil }
                    total += section * 100_000_000
                    section = 0
                    currentDigit = 0
                    hasCurrentDigit = false
                    sawZero = false
                default:
                    return nil
                }
            }
        }
        return total + section + (hasCurrentDigit ? currentDigit : 0)
    }
}
