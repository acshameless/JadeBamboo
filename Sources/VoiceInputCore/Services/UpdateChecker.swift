import AppKit
import Foundation

public enum UpdateCheckStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String, commit: String)
    case updateAvailable(latestVersion: String, latestCommit: String?, releaseURL: URL, releaseNotes: String)
    case failed(String)
}

/// Lightweight, zero-telemetry GitHub Releases + main commit ID update checker.
public final class UpdateChecker: @unchecked Sendable {
    public static let shared = UpdateChecker()
    public static let releasesAPIURL = URL(string: "https://api.github.com/repos/acshameless/voice-input/releases/latest")!
    public static let mainCommitAPIURL = URL(string: "https://api.github.com/repos/acshameless/voice-input/commits/main")!
    public static let releasesPageURL = URL(string: "https://github.com/acshameless/voice-input/releases/latest")!

    public static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.1"
    }

    public static var currentCommit: String {
        let raw = (Bundle.main.infoDictionary?["CFBundleGitCommit"] as? String) ?? ""
        return raw.isEmpty ? "dev" : raw
    }

    public static var versionWithCommit: String {
        "v\(currentVersion) (\(currentCommit))"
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
        let localCommit = Self.currentCommit

        // Fetch latest main commit SHA in parallel (best-effort)
        let remoteMainCommit = await fetchLatestMainCommit(userAgent: "VoiceInput/\(current)")

        // 1. Primary: GitHub Releases JSON API
        var req = URLRequest(url: Self.releasesAPIURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("VoiceInput/\(current)", forHTTPHeaderField: "User-Agent")

        if let (data, response) = try? await session.data(for: req),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           let release = try? JSONDecoder().decode(GitHubLatestRelease.self, from: data) {
            let latest = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let hasNewerTag = Self.isVersion(latest, newerThan: current)
            let hasNewerCommit = (remoteMainCommit != nil && localCommit != "dev" && remoteMainCommit != localCommit)
            if hasNewerTag || hasNewerCommit {
                let url = URL(string: release.htmlURL) ?? Self.releasesPageURL
                return .updateAvailable(
                    latestVersion: hasNewerTag ? latest : current,
                    latestCommit: remoteMainCommit,
                    releaseURL: url,
                    releaseNotes: release.body ?? ""
                )
            }
            return .upToDate(currentVersion: current, commit: localCommit)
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
                    return .updateAvailable(latestVersion: latest, latestCommit: remoteMainCommit, releaseURL: finalURL, releaseNotes: "")
                }
                return .upToDate(currentVersion: current, commit: localCommit)
            }
        }

        return .failed(L10n.t("update_failed"))
    }

    private func fetchLatestMainCommit(userAgent: String) async -> String? {
        var req = URLRequest(url: Self.mainCommitAPIURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let obj = try? JSONDecoder().decode(GitHubCommitRef.self, from: data) else {
            return nil
        }
        return String(obj.sha.prefix(7))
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

private struct GitHubCommitRef: Decodable {
    let sha: String
}
