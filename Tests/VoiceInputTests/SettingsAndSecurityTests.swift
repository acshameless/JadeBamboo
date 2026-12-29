import AppKit
import Foundation
import Security
import XCTest
@testable import VoiceInputCore

final class SettingsAndSecurityTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var secretStore: InMemorySecretStore!

    override func setUp() {
        super.setUp()
        suiteName = "com.voiceinput.tests.settings.\(UUID().uuidString)"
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

    func testDefaultLanguageIsAutoDetectAndPersists() {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(settings.language, .auto)
        XCTAssertEqual(settings.language.rawValue, "auto")
        XCTAssertNil(settings.language.whisperLanguageCode)

        settings.language = .japanese
        let reloaded = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(reloaded.language, .japanese)
        XCTAssertEqual(reloaded.language.whisperLanguageCode, "ja")
    }

    func testAllSevenLanguagesAvailableIncludingTraditionalChinese() {
        let codes = Set(RecognitionLanguage.allCases.map(\.rawValue))
        XCTAssertEqual(codes, ["auto", "zh-CN", "zh-TW", "en-US", "ja-JP", "ko-KR", "fr-FR"])
        XCTAssertEqual(RecognitionLanguage.chineseTraditional.whisperLanguageCode, "zh")
        XCTAssertEqual(RecognitionLanguage.chineseTraditional.locale.identifier, "zh-TW")
    }

    func testLLMSettingsAtomicSaveAndKeychainFailureDoesNotCorruptExistingConfig() throws {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        try settings.saveLLMConfiguration(
            baseURL: "https://api.openai.com/v1",
            apiKey: "sk-initial-key",
            model: "gpt-4o-mini"
        )
        XCTAssertNil(defaults.string(forKey: AppSettings.Keys.llmAPIKey))
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.llmAPIKey), "sk-initial-key")

        secretStore.saveFailure = .osStatus(errSecAuthFailed)
        XCTAssertThrowsError(try settings.saveLLMConfiguration(
            baseURL: "https://api.other-provider.com/v1",
            apiKey: "sk-new-key",
            model: "other-model"
        ))
        XCTAssertEqual(settings.llmBaseURL, "https://api.openai.com/v1")
        XCTAssertEqual(settings.llmModel, "gpt-4o-mini")
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.llmAPIKey), "sk-initial-key")

        secretStore.saveFailure = nil
        secretStore.deleteFailure = .osStatus(errSecInteractionNotAllowed)
        XCTAssertThrowsError(try settings.saveLLMConfiguration(
            baseURL: "https://api.openai.com/v1",
            apiKey: "",
            model: "gpt-4o-mini"
        ))
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.llmAPIKey), "sk-initial-key")

        secretStore.deleteFailure = nil
        try settings.saveLLMConfiguration(
            baseURL: "https://api.openai.com/v1",
            apiKey: "",
            model: "gpt-4o-mini"
        )
        XCTAssertEqual(settings.llmAPIKey, "")
        XCTAssertFalse(settings.isLLMConfigured)
    }

    func testLegacyUserDefaultsAPIKeyMigratesAndPreservesOnFailure() {
        defaults.set("sk-legacy-secret", forKey: AppSettings.Keys.llmAPIKey)
        secretStore.saveFailure = .osStatus(errSecAuthFailed)

        let failedSettings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertNotNil(failedSettings.lastSecretError)
        XCTAssertEqual(defaults.string(forKey: AppSettings.Keys.llmAPIKey), "sk-legacy-secret")

        secretStore.saveFailure = nil
        XCTAssertEqual(failedSettings.llmAPIKey, "sk-legacy-secret")
        XCTAssertNil(defaults.string(forKey: AppSettings.Keys.llmAPIKey))
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.llmAPIKey), "sk-legacy-secret")
    }

    func testKeychainSecretStoreRealLogicWithMockSecItemClient() {
        let client = MockSecItemClient()
        let store = KeychainSecretStore(service: "com.voiceinput.test", client: client)

        // Read missing -> success(nil)
        XCTAssertEqual(store.readSecret(account: "apiKey"), .success(nil))

        // Save new item -> adds with kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        XCTAssertNoThrow(try store.saveSecret("sk-secret-1", account: "apiKey").get())
        XCTAssertEqual(
            client.lastAddedAttributes[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
        XCTAssertEqual(store.readSecret(account: "apiKey"), .success("sk-secret-1"))

        // Update existing item in-place
        XCTAssertNoThrow(try store.saveSecret("sk-secret-2", account: "apiKey").get())
        XCTAssertEqual(store.readSecret(account: "apiKey"), .success("sk-secret-2"))

        // Error propagation
        client.nextCopyStatus = errSecInteractionNotAllowed
        XCTAssertEqual(store.readSecret(account: "apiKey"), .failure(.osStatus(errSecInteractionNotAllowed)))
        client.nextCopyStatus = nil

        // Delete succeeds; deleting missing item also returns success
        XCTAssertNoThrow(try store.deleteSecret(account: "apiKey").get())
        XCTAssertNoThrow(try store.deleteSecret(account: "apiKey").get())
        XCTAssertEqual(store.readSecret(account: "apiKey"), .success(nil))
    }

    func testASRSettingsPersistenceAndKeychainStorage() throws {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(settings.asrEngine, .appleSpeech)
        XCTAssertFalse(settings.isWhisperASRConfigured)

        try settings.saveASRConfiguration(
            engine: .whisperAPI,
            baseURL: "https://api.siliconflow.cn/v1",
            apiKey: "sk-asr-secret",
            model: "FunAudioLLM/SenseVoiceSmall"
        )

        XCTAssertEqual(settings.asrEngine, .whisperAPI)
        XCTAssertTrue(settings.isWhisperASRConfigured)
        XCTAssertNil(defaults.string(forKey: AppSettings.Keys.asrAPIKey))
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.asrAPIKey), "sk-asr-secret")

        let reloaded = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(reloaded.asrEngine, .whisperAPI)
        XCTAssertEqual(reloaded.asrBaseURL, "https://api.siliconflow.cn/v1")
        XCTAssertEqual(reloaded.asrModel, "FunAudioLLM/SenseVoiceSmall")
        XCTAssertEqual(reloaded.asrAPIKey, "sk-asr-secret")
    }

    func testFileBackedStoresPermissions0600AndCorruptQuarantine() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("jb-store-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Corrupt JSON quarantined to .corrupt.bak
        let histFile = tempDir.appendingPathComponent("history.json")
        try Data("{corrupt json".utf8).write(to: histFile)
        let hist = DictationHistoryStore(defaults: nil, storageFileURL: histFile)
        XCTAssertTrue(hist.records.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: histFile.path + ".corrupt.bak"))

        // 2. Append persists rawText and enforces 0600 permissions
        hist.append(text: "Python", rawText: "配森", sourceAppName: "Xcode", engineLabel: "Whisper", languageLabel: "Auto", latencyMs: 120)
        hist.flush()
        XCTAssertEqual(hist.records.first?.rawText, "配森")
        XCTAssertEqual(hist.records.first?.hasDistinctRawText, true)
        let attrs = try FileManager.default.attributesOfItem(atPath: histFile.path)
        let posix = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(posix, 0o600)

        // 3. PersonalVoiceProfileStore file-backed + removable learned term
        let profileFile = tempDir.appendingPathComponent("profile.json")
        let profile = PersonalVoiceProfileStore(defaults: nil, storageFileURL: profileFile)
        profile.learn(from: "Cloudflare Workers JadeBamboo")
        profile.learn(from: "Cloudflare Pages JadeBamboo")
        XCTAssertTrue(profile.topLearnedTerms().contains("Cloudflare"))
        profile.removeLearnedTerm("Cloudflare")
        XCTAssertFalse(profile.topLearnedTerms().contains("Cloudflare"))
        profile.flush()
        let pAttrs = try FileManager.default.attributesOfItem(atPath: profileFile.path)
        XCTAssertEqual((pAttrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testUpdateCheckerSemVer20AndTagOnlyGating() async {
        // SemVer 2.0.0 comparator
        XCTAssertTrue(UpdateChecker.isVersion("0.9.10", newerThan: "0.9.2"))
        XCTAssertTrue(UpdateChecker.isVersion("1.0.0", newerThan: "1.0.0-rc.1"))
        XCTAssertTrue(UpdateChecker.isVersion("1.0.0-beta.2", newerThan: "1.0.0-beta.1"))
        XCTAssertFalse(UpdateChecker.isVersion("1.0.0-rc.1", newerThan: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isVersion("0.9.1+build.123", newerThan: "0.9.1"))
        XCTAssertFalse(UpdateChecker.isVersion("0.9.1", newerThan: "0.9.1"))

        // Mock release with same tag -> MUST return upToDate (never commit-drift false positive)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let checker = UpdateChecker(session: session, currentVersion: "0.9.5", currentCommit: "abc1234")

        MockURLProtocol.handler = { request in
            let body = """
            {"tag_name":"v0.9.5","html_url":"https://github.com/acshameless/JadeBamboo/releases/tag/v0.9.5","body":"notes"}
            """
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(body.utf8))
        }
        let sameStatus = await checker.checkForUpdates()
        if case .upToDate(let ver, let commit) = sameStatus {
            XCTAssertEqual(ver, "0.9.5")
            XCTAssertEqual(commit, "abc1234")
        } else {
            XCTFail("Expected .upToDate for same tag, got \(sameStatus)")
        }

        // Mock release with newer tag + spoofed URL -> falls back to canonical releasesPageURL
        MockURLProtocol.handler = { request in
            let body = """
            {"tag_name":"v9.9.9","html_url":"https://evil.example.com/phish","body":"release notes"}
            """
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(body.utf8))
        }
        let newerStatus = await checker.checkForUpdates()
        if case let .updateAvailable(ver, _, url, _) = newerStatus {
            XCTAssertEqual(ver, "9.9.9")
            XCTAssertEqual(url, UpdateChecker.releasesPageURL)
        } else {
            XCTFail("Expected .updateAvailable for v9.9.9, got \(newerStatus)")
        }
    }

    func testModelDownloadSourceRegionDefault() {
        XCTAssertEqual(ModelDownloadSource.defaultSource(regionCode: "CN", preferredLanguage: "zh-Hans-CN"), .modelScope)
        XCTAssertEqual(ModelDownloadSource.defaultSource(regionCode: "US", preferredLanguage: "en-US"), .huggingFace)
        XCTAssertEqual(ModelDownloadSource.defaultSource(regionCode: "TW", preferredLanguage: "zh-Hant-TW"), .huggingFace)
        XCTAssertEqual(ModelDownloadSource.defaultSource(regionCode: nil, preferredLanguage: "zh-Hans"), .modelScope)
    }

    func testCodeReviewSecurityDefaultsAndAppProfileMatching() {
        // 1. Sensitive pasteboard markers
        XCTAssertTrue(ClipboardHistoryStore.containsSensitiveMarker(types: [
            .string,
            NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        ]))
        XCTAssertTrue(ClipboardHistoryStore.containsSensitiveMarker(types: [
            NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        ]))
        XCTAssertFalse(ClipboardHistoryStore.containsSensitiveMarker(types: [.string]))

        // 2. Safe defaults
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertFalse(settings.autoPressEnter)
        XCTAssertFalse(settings.captureSystemClipboardHistory)
        XCTAssertTrue(settings.smartPunctuationEnabled)
        XCTAssertTrue(settings.saveDictationHistory)
        XCTAssertFalse(settings.showDraftPadOnSuccess)
        XCTAssertFalse(settings.sendVoiceProfileToLLM)
        let profile = PersonalVoiceProfileStore(defaults: defaults)
        XCTAssertFalse(profile.voiceprintFilterEnabled)

        // 3. Per-App Profiles: case-insensitive, expanded Terminals/IDEs, credential managers
        XCTAssertEqual(AppProfileRuleEngine.classify(bundleID: "com.apple.Terminal"), .terminalOrIDE)
        XCTAssertEqual(AppProfileRuleEngine.classify(bundleID: "COM.GITHUB.WEZ.WEZTERM"), .terminalOrIDE)
        XCTAssertEqual(AppProfileRuleEngine.classify(bundleID: "dev.zed.Zed"), .terminalOrIDE)
        XCTAssertEqual(AppProfileRuleEngine.classify(bundleID: "com.exafunction.windsurf"), .terminalOrIDE)
        XCTAssertEqual(AppProfileRuleEngine.classify(bundleID: "com.tencent.xinWeChat"), .chatOrIM)
        XCTAssertFalse(AppProfileRuleEngine.shouldAutoPressEnter(globalAutoEnter: true, smartProfilesEnabled: true, category: .terminalOrIDE))
        XCTAssertFalse(AppProfileRuleEngine.shouldAutoPressEnter(globalAutoEnter: true, smartProfilesEnabled: true, category: .documentOrMail))
        XCTAssertTrue(AppProfileRuleEngine.shouldAutoPressEnter(globalAutoEnter: true, smartProfilesEnabled: true, category: .chatOrIM))
        XCTAssertTrue(AppProfileRuleEngine.shouldAutoPressEnter(globalAutoEnter: true, smartProfilesEnabled: true, category: .general))
        XCTAssertTrue(AppProfileRuleEngine.shouldAutoPressEnter(globalAutoEnter: true, smartProfilesEnabled: false, category: .terminalOrIDE))
        XCTAssertTrue(AppProfileRuleEngine.isCredentialManager(bundleID: "com.1password.1password"))
        XCTAssertTrue(AppProfileRuleEngine.isCredentialManager(bundleID: "com.apple.Passwords"))
        XCTAssertFalse(AppProfileRuleEngine.isCredentialManager(bundleID: "com.apple.Notes"))

        // 4. Same-PID window/tab/channel switch
        let sigA = WindowFocusSignature(windowElement: nil, windowTitle: "Slack - #general")
        let sigB = WindowFocusSignature(windowElement: nil, windowTitle: "Slack - #boss-dm")
        XCTAssertTrue(sigA.matches(sigA))
        XCTAssertFalse(sigA.matches(sigB))
    }

    func testPrivateHostValidationAndSSRFMetadataBlocking() {
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("localhost"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("127.0.0.1"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("::1"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("10.0.0.5"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("172.16.0.1"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("192.168.1.50"))

        // Reject spoofed DNS, octal IPv4, link-local cloud metadata, and public IPs
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("10.1.1.1.evil.com"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("192.168.1.1.attacker.cn"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("10.evil.com"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("evil.local"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("172.32.0.1"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("8.8.8.8"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("0177.0.0.1"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("169.254.169.254"))
        XCTAssertTrue(LANASRDiscoveryService.isBlockedLinkLocalOrMetadataHost("169.254.169.254"))
        XCTAssertTrue(LANASRDiscoveryService.isBlockedLinkLocalOrMetadataHost("fe80::1"))

        XCTAssertNoThrow(try LLMRefiner.validatedEndpointURL(baseURL: "http://192.168.1.50:8080/v1"))
        XCTAssertThrowsError(try LLMRefiner.validatedEndpointURL(baseURL: "https://169.254.169.254/latest"))
        XCTAssertThrowsError(try WhisperTranscriptionService.validatedTranscriptionURL(baseURL: "https://169.254.169.254/v1"))
    }

    func testClipboardHistoryAndCustomVocabulary() {
        let clip = ClipboardHistoryStore(defaults: defaults)
        clip.append(text: "old-secret-code", sourceLabel: "Previous Clipboard")
        clip.append(text: "dictated line", sourceLabel: "Cursor")
        clip.append(text: "old-secret-code", sourceLabel: "Previous Clipboard")
        XCTAssertEqual(clip.records.count, 2)
        XCTAssertEqual(clip.records.first?.text, "old-secret-code")

        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        settings.customVocabulary = "VoiceInput, Qwen3-ASR，ModelScope\nCloudflare"
        XCTAssertEqual(settings.customVocabularyTerms, ["VoiceInput", "Qwen3-ASR", "ModelScope", "Cloudflare"])
    }

    @MainActor
    func testLANNodeDefaultURLIsBlankToPreventAccidentalExfiltration() {
        let testSettings = AppSettings(defaults: defaults, secretStore: secretStore)
        let vm = SettingsViewModel(
            settings: testSettings,
            historyStore: DictationHistoryStore(defaults: defaults),
            clipboardStore: ClipboardHistoryStore(defaults: defaults)
        )
        XCTAssertEqual(vm.lanBaseURL, "")
    }
}
