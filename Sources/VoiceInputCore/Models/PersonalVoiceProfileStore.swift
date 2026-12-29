import Foundation

public extension Notification.Name {
    /// Dedicated notification for voice profile changes so it does not spoof AppSettings (I2-ARCH-P2-02).
    static let voiceInputVoiceProfileDidChange = Notification.Name("VoiceInput.voiceProfileDidChange")
}

/// Selectable local accent / dialect profile to improve recognition accuracy for regional speakers.
public enum AccentProfile: String, CaseIterable, Codable, Sendable {
    case standard = "standard"
    case chineseNorthern = "zh-north"
    case chineseShandong = "zh-sd"
    case chineseNortheast = "zh-ne"
    case chineseHenan = "zh-ha"
    case chineseNorthwest = "zh-nw"
    case chineseSouthwest = "zh-sw"
    case chineseHunanHubei = "zh-hb"
    case chineseSouthern = "zh-south"
    case chineseCantonese = "zh-yue"
    case chineseMinnan = "zh-min"
    case englishUS = "en-US"
    case englishUK = "en-GB"
    case englishAU = "en-AU"
    case englishIN = "en-IN"

    /// Routed through L10n for all 5 UI languages (I5-PROD-P2-03, I2-SET-P3-06).
    public var displayName: String {
        L10n.t("accent_\(rawValue)")
    }

    /// Optional Apple Speech locale override when user dictates in English with a specific regional accent.
    public var englishLocaleOverride: Locale? {
        switch self {
        case .englishUS: return Locale(identifier: "en-US")
        case .englishUK: return Locale(identifier: "en-GB")
        case .englishAU: return Locale(identifier: "en-AU")
        case .englishIN: return Locale(identifier: "en-IN")
        default: return nil
        }
    }

    /// Concise local conditioning note for LLM refinement / Whisper dialect awareness.
    public var promptHint: String? {
        switch self {
        case .standard: return nil
        case .chineseNorthern: return "Speaker has a Northern Chinese / Beijing-Hebei accent (watch erhua 儿化音 and colloquial northern phrasing)."
        case .chineseShandong: return "Speaker has a Shandong (Qilu) accent (watch retroflex/flat consonants, tone shifts, and Shandong colloquialisms like 俺/啥)."
        case .chineseNortheast: return "Speaker has a Northeastern Mandarin accent (watch r/y shifts, flat/retroflex consonants, and northeastern expressions)."
        case .chineseHenan: return "Speaker has a Henan / Central Plains Mandarin accent (watch tone contours and Central Plains regional terms)."
        case .chineseNorthwest: return "Speaker has a Shaanxi / Northwestern Mandarin accent (watch tone shifts and Guanzhong regional phrasing)."
        case .chineseSouthwest: return "Speaker has a Sichuan/Chongqing Southwestern Mandarin accent (watch n/l, f/h, z/zh homophones)."
        case .chineseHunanHubei: return "Speaker has a Hunan/Hubei (Xiang/Chu) accent (watch n/l, f/h, en/eng, in/ing homophones)."
        case .chineseSouthern: return "Speaker has a Wu/Jiangsu-Zhejiang accent (watch in/ing, en/eng, z/zh homophones)."
        case .chineseCantonese: return "Speaker has a Cantonese/Southern Chinese accent (watch flat/retroflex & nasal homophones)."
        case .chineseMinnan: return "Speaker has a Minnan/Taiwanese Mandarin accent (watch f/h, z/zh, c/ch, s/sh & Taiwanese terminology)."
        case .englishUS: return "Speaker uses American English accent."
        case .englishUK: return "Speaker uses British English accent and spelling."
        case .englishAU: return "Speaker uses Australian English accent."
        case .englishIN: return "Speaker uses Indian/Singaporean English accent."
        }
    }
}

public enum DetectedTone: String, Codable, Sendable {
    case calm = "平和"
    case inquisitive = "疑问"
    case energetic = "激昂"

    public static func infer(text: String, peakRMS: Double) -> DetectedTone {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("？") || trimmed.hasSuffix("?") {
            return .inquisitive
        }
        if trimmed.hasSuffix("！") || trimmed.hasSuffix("!") || peakRMS >= 0.78 {
            return .energetic
        }
        return .calm
    }
}

/// 100% on-device adaptive voice memory stored in Application Support with 0600 permissions
/// and Time Machine exclusion (I2-SEC-P1-03, I2-SEC-P2-01), with .corrupt.bak quarantine (DATA-P1-28).
public final class PersonalVoiceProfileStore: @unchecked Sendable {
    public static let shared = PersonalVoiceProfileStore()

    public struct Snapshot: Codable, Sendable {
        public var accent: AccentProfile = .standard
        public var termFrequencies: [String: Int] = [:]
        public var totalDictations: Int = 0
        public var voiceprintVector: [Float]? = nil
        public var voiceprintSamplesCount: Int = 0
        public var voiceprintFilterEnabled: Bool = false

        public init() {}
    }

    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.voiceinput.voiceprofile.io", qos: .utility)
    private let defaults: UserDefaults?
    private let storageFileURL: URL?
    private let storageKey = "VoiceInput.personalVoiceProfile"
    private let corruptBackupKey = "VoiceInput.personalVoiceProfile.corruptBackup"
    private let maxTrackedTerms = 180
    private var state: Snapshot

    public init(defaults: UserDefaults? = nil, storageFileURL: URL? = nil) {
        if let customDefaults = defaults {
            self.defaults = customDefaults
            self.storageFileURL = nil
            if let data = customDefaults.data(forKey: storageKey) {
                if let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) {
                    self.state = decoded
                } else {
                    customDefaults.set(data, forKey: corruptBackupKey)
                    AppLogger.storage.error("PersonalVoiceProfileStore: corrupt UserDefaults JSON quarantined.")
                    self.state = Snapshot()
                }
            } else {
                self.state = Snapshot()
            }
        } else {
            self.defaults = nil
            let fileURL = storageFileURL
                ?? AppLogger.appSupportDirectory().appendingPathComponent("voice-profile.json", isDirectory: false)
            self.storageFileURL = fileURL

            var loaded = Snapshot()
            let fm = FileManager.default
            if fm.fileExists(atPath: fileURL.path) {
                if let data = try? Data(contentsOf: fileURL) {
                    if let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) {
                        loaded = decoded
                    } else {
                        Self.quarantineCorruptFile(fileURL, rawData: data)
                    }
                }
            } else if storageFileURL == nil, let legacyData = UserDefaults.standard.data(forKey: storageKey) {
                // I2-SEC-P1-03: Migrate voiceprint & terms out of 0644 plist to 0600 App Support file.
                if let decoded = try? JSONDecoder().decode(Snapshot.self, from: legacyData) {
                    loaded = decoded
                    Self.writeAtomicSecure(data: legacyData, to: fileURL)
                } else {
                    Self.quarantineCorruptFile(fileURL, rawData: legacyData)
                }
            }
            if storageFileURL == nil && UserDefaults.standard.object(forKey: storageKey) != nil {
                UserDefaults.standard.removeObject(forKey: storageKey)
            }
            self.state = loaded
        }
    }

    public var accent: AccentProfile {
        get {
            lock.lock()
            defer { lock.unlock() }
            return state.accent
        }
        set {
            lock.lock()
            state.accent = newValue
            let snap = state
            lock.unlock()
            schedulePersist(snap)
            NotificationCenter.default.post(name: .voiceInputVoiceProfileDidChange, object: self)
        }
    }

    public var totalDictations: Int {
        lock.lock()
        defer { lock.unlock() }
        return state.totalDictations
    }

    public var voiceprintFilterEnabled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return state.voiceprintFilterEnabled
        }
        set {
            lock.lock()
            state.voiceprintFilterEnabled = newValue
            let snap = state
            lock.unlock()
            schedulePersist(snap)
            NotificationCenter.default.post(name: .voiceInputVoiceProfileDidChange, object: self)
        }
    }

    public var voiceprintSamplesCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return state.voiceprintSamplesCount
    }

    /// Requires at least 3 enrolled voice samples before actively filtering out other speakers.
    public var enrolledVoiceprint: [Float]? {
        lock.lock()
        defer { lock.unlock() }
        guard state.voiceprintSamplesCount >= 3 else { return nil }
        return state.voiceprintVector
    }

    /// Updates the local speaker voiceprint from a clean utterance (100% on-device EMA).
    public func enrollVoiceprint(from samples: [Int16]) {
        guard let vec = SpeakerVoiceprintFilter.extractVector(from: samples) else { return }
        lock.lock()
        state.voiceprintVector = SpeakerVoiceprintFilter.blend(existing: state.voiceprintVector, sample: vec)
        state.voiceprintSamplesCount += 1
        let snap = state
        lock.unlock()
        schedulePersist(snap)
    }

    /// Resets only the speaker voiceprint vector while keeping accent & learned terms (DATA-P3-01).
    public func resetVoiceprintOnly() {
        lock.lock()
        state.voiceprintVector = nil
        state.voiceprintSamplesCount = 0
        let snap = state
        lock.unlock()
        schedulePersist(snap)
        NotificationCenter.default.post(name: .voiceInputVoiceProfileDidChange, object: self)
    }

    /// Returns the top recurring personal / technical terms learned locally (sorted by frequency).
    public func topLearnedTerms(limit: Int = 20) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return state.termFrequencies
            .filter { $0.value >= 2 }
            .sorted { a, b in a.value == b.value ? a.key < b.key : a.value > b.value }
            .prefix(limit)
            .map(\.key)
    }

    /// Removes a specific learned term (I2-GTM-P2-03).
    public func removeLearnedTerm(_ term: String) {
        lock.lock()
        state.termFrequencies.removeValue(forKey: term)
        let snap = state
        lock.unlock()
        schedulePersist(snap)
        NotificationCenter.default.post(name: .voiceInputVoiceProfileDidChange, object: self)
    }

    /// Extracts recurring technical identifiers / English proper terms from a completed transcript.
    public func learn(from transcript: String) {
        let tokens = Self.extractCandidateTerms(from: transcript)
        lock.lock()
        state.totalDictations += 1
        for token in tokens {
            state.termFrequencies[token, default: 0] += 1
        }
        if state.termFrequencies.count > maxTrackedTerms {
            let trimmed = state.termFrequencies
                .sorted { $0.value > $1.value }
                .prefix(maxTrackedTerms)
            state.termFrequencies = Dictionary(uniqueKeysWithValues: trimmed.map { ($0.key, $0.value) })
        }
        let snap = state
        lock.unlock()
        schedulePersist(snap)
    }

    /// Exports local voice profile & learned terms as JSON (I5-PROD-P2-05).
    public func exportJSON() throws -> Data {
        lock.lock()
        let snap = state
        lock.unlock()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(snap)
    }

    public func reset() {
        lock.lock()
        state = Snapshot()
        if let defaults = defaults {
            defaults.removeObject(forKey: storageKey)
        } else if let fileURL = storageFileURL {
            ioQueue.async { try? FileManager.default.removeItem(at: fileURL) }
        }
        lock.unlock()
        NotificationCenter.default.post(name: .voiceInputVoiceProfileDidChange, object: self)
    }

    public func flush() {
        ioQueue.sync {}
    }

    private func schedulePersist(_ snapshot: Snapshot) {
        if let defaults = defaults {
            do {
                let data = try JSONEncoder().encode(snapshot)
                defaults.set(data, forKey: storageKey)
            } catch {
                AppLogger.storage.error("PersonalVoiceProfileStore encode failed: \(error.localizedDescription, privacy: .public)")
            }
            return
        }
        guard let fileURL = storageFileURL else { return }
        ioQueue.async {
            do {
                let data = try JSONEncoder().encode(snapshot)
                Self.writeAtomicSecure(data: data, to: fileURL)
            } catch {
                AppLogger.storage.error("PersonalVoiceProfileStore persist failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static func quarantineCorruptFile(_ fileURL: URL, rawData: Data) {
        let backupURL = fileURL.appendingPathExtension("corrupt.bak")
        writeAtomicSecure(data: rawData, to: backupURL)
        AppLogger.storage.error("PersonalVoiceProfileStore: corrupt JSON backed up to \(backupURL.lastPathComponent, privacy: .public)")
    }

    private static func writeAtomicSecure(data: Data, to fileURL: URL) {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try data.write(to: fileURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            var mutableURL = fileURL
            var rv = URLResourceValues()
            rv.isExcludedFromBackup = true
            try? mutableURL.setResourceValues(rv)
        } catch {
            AppLogger.storage.error("PersonalVoiceProfileStore write error: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "that", "this", "with", "from", "have", "are", "was", "were",
        "you", "your", "not", "but", "can", "will", "just", "like", "what", "when", "where",
        "how", "why", "who", "all", "one", "two", "out", "about", "there", "their", "then"
    ]

    private static let secretPrefixes = [
        "sk-", "pk-", "rk-", "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_",
        "aiza", "xoxb-", "xoxp-", "xoxa-", "akia", "asia", "eyj", "hf_", "gsk_", "pplx-"
    ]

    // I2-REL-P3-03: Compile-time constant literal regex fails fast instead of silent try?.
    private static let candidateTermRegex: NSRegularExpression = {
        do {
            return try NSRegularExpression(pattern: #"[A-Za-z][A-Za-z0-9._+-]{2,24}"#)
        } catch {
            preconditionFailure("Invalid candidateTermRegex: \(error)")
        }
    }()

    /// Rejects API keys, tokens, hex strings, and high-entropy secrets (SEC-P1-4).
    public static func looksLikeSecretToken(_ word: String) -> Bool {
        let lower = word.lowercased()
        if secretPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return true
        }
        // Long mixed-alphanumeric or hex-like token (>=12 chars with >=4 digits)
        let digitCount = word.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }.count
        if word.count >= 12 && digitCount >= 4 {
            return true
        }
        // High Shannon entropy (>= 3.8 bits/char) on long tokens (>= 14 chars)
        if word.count >= 14 {
            var counts: [Character: Int] = [:]
            for c in word { counts[c, default: 0] += 1 }
            let total = Double(word.count)
            var entropy = 0.0
            for count in counts.values {
                let p = Double(count) / total
                entropy -= p * log2(p)
            }
            if entropy >= 3.8 && digitCount >= 2 {
                return true
            }
        }
        return false
    }

    public static func extractCandidateTerms(from text: String) -> [String] {
        let ns = text as NSString
        let matches = candidateTermRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var result: [String] = []
        for match in matches {
            let word = ns.substring(with: match.range)
            if !stopWords.contains(word.lowercased()) && !looksLikeSecretToken(word) {
                result.append(word)
            }
        }
        return result
    }
}
