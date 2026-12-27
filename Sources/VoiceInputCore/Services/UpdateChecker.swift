import AppKit
import Foundation

public enum UpdateCheckStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case updateAvailable(latestVersion: String, releaseURL: URL, releaseNotes: String)
    case failed(String)
}

/// Lightweight, zero-telemetry GitHub Releases update checker for VoiceInput.
public final class UpdateChecker: @unchecked Sendable {
    public static let shared = UpdateChecker()
    public static let releasesAPIURL = URL(string: "https://api.github.com/repos/acshameless/voice-input/releases/latest")!
    public static let releasesPageURL = URL(string: "https://github.com/acshameless/voice-input/releases/latest")!

    public static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.1"
    }

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session = session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 10
            config.timeoutIntervalForResource = 12
            self.session = URLSession(configuration: config)
        }
    }

    public func checkForUpdates() async -> UpdateCheckStatus {
        let current = Self.currentVersion.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))

        // 1. Primary: GitHub Releases JSON API
        var req = URLRequest(url: Self.releasesAPIURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("VoiceInput/\(current)", forHTTPHeaderField: "User-Agent")

        if let (data, response) = try? await session.data(for: req),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           let release = try? JSONDecoder().decode(GitHubLatestRelease.self, from: data) {
            let latest = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            if Self.isVersion(latest, newerThan: current) {
                let url = URL(string: release.htmlURL) ?? Self.releasesPageURL
                return .updateAvailable(latestVersion: latest, releaseURL: url, releaseNotes: release.body ?? "")
            }
            return .upToDate(currentVersion: current)
        }

        // 2. Fallback: Follow /releases/latest HTML redirect (zero API rate limits!)
        var htmlReq = URLRequest(url: Self.releasesPageURL)
        htmlReq.httpMethod = "HEAD"
        htmlReq.setValue("VoiceInput/\(current)", forHTTPHeaderField: "User-Agent")

        if let (_, response) = try? await session.data(for: htmlReq),
           let finalURL = response.url {
            let parts = finalURL.path.split(separator: "/")
            if let tagIdx = parts.firstIndex(of: "tag"), tagIdx + 1 < parts.count {
                let latest = String(parts[tagIdx + 1]).trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                if Self.isVersion(latest, newerThan: current) {
                    return .updateAvailable(latestVersion: latest, releaseURL: finalURL, releaseNotes: "")
                }
                return .upToDate(currentVersion: current)
            }
        }

        return .failed(L10n.t("update_failed"))
    }

    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = candidate.split(separator: ".").compactMap { Int($0) }
        let b = current.split(separator: ".").compactMap { Int($0) }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}

private struct GitHubLatestRelease: Decodable {
    let tagName: String
    let htmlURL: String
    let body: String?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body
    }
}
