import Foundation
import XCTest
@testable import VoiceInputCore

final class LocalizationAndBundleTests: XCTestCase {
    func testAllL10nKeysHaveCompleteFiveLanguageTranslationsAndMatchingFormatSpecifiers() {
        let keys = L10n.allKeys
        XCTAssertGreaterThan(keys.count, 100, "Expected rich L10n catalog")

        let placeholderRegex = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?(?:\\.\\d+)?(?:ll|l)?[@dufxes]")

        for key in keys.sorted() {
            guard let entry = L10n.rawEntry(for: key) else {
                XCTFail("Missing entry for key '\(key)'")
                continue
            }
            var baselineSpecifiers: [String]?
            for lang in AppUILanguage.allCases {
                let value = entry[lang]
                XCTAssertNotNil(value, "Missing translation for key '\(key)' in '\(lang.rawValue)'")
                XCTAssertFalse(
                    (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "Empty translation for key '\(key)' in '\(lang.rawValue)'"
                )
                if let str = value {
                    let ns = str as NSString
                    let matches = placeholderRegex.matches(in: str, range: NSRange(location: 0, length: ns.length))
                    let specs = matches.map { ns.substring(with: $0.range) }.sorted()
                    if let expected = baselineSpecifiers {
                        XCTAssertEqual(
                            specs, expected,
                            "Format specifiers mismatch for key '\(key)' in '\(lang.rawValue)': got \(specs), expected \(expected)"
                        )
                    } else {
                        baselineSpecifiers = specs
                    }
                }
            }
        }
    }

    func testAllAccentProfilesHaveL10nKeys() {
        for accent in AccentProfile.allCases {
            let key = "accent_\(accent.rawValue)"
            XCTAssertNotNil(L10n.rawEntry(for: key), "Missing L10n entry for AccentProfile '\(accent.rawValue)'")
        }
    }

    func testInfoPlistATSAndLocalizedUsageStringsContract() throws {
        // Locate repository root relative to this test file
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let plistURL = repoRoot.appendingPathComponent("Resources/Info.plist")
        guard FileManager.default.fileExists(atPath: plistURL.path) else {
            return
        }

        let data = try Data(contentsOf: plistURL)
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        )
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, "com.voiceinput.app")

        // ATS: must allow local networking only, NEVER blanket NSAllowsArbitraryLoads
        let ats = try XCTUnwrap(plist["NSAppTransportSecurity"] as? [String: Any])
        XCTAssertEqual(ats["NSAllowsLocalNetworking"] as? Bool, true)
        XCTAssertNil(ats["NSAllowsArbitraryLoads"])

        // Localized InfoPlist.strings exist for all 5 languages
        for locale in ["en", "zh-Hans", "ja", "ko", "fr"] {
            let stringsURL = repoRoot.appendingPathComponent("Resources/\(locale).lproj/InfoPlist.strings")
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: stringsURL.path),
                "Missing localized InfoPlist.strings for \(locale)"
            )
        }
    }
}
