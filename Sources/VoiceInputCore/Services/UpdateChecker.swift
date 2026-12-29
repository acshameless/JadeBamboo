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
    public static let releasesAPIURL = URL(string: "https://api.github.com/repos/acshameless/JadeBamboo/releases/latest")!
    public static let mainCommitAPIURL = URL(string: "https://api.github.com/repos/acshameless/JadeBamboo/commits/main")!
    public static let releasesPageURL = URL(string: "https://github.com/acshameless/JadeBamboo/releases/latest")!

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
    private let currentVersionOverride: String?
    private let currentCommitOverride: String?

    public init(
        session: URLSession? = nil,
        currentVersion: String? = nil,
        currentCommit: String? = nil
    ) {
        self.currentVersionOverride = currentVersion
        self.currentCommitOverride = currentCommit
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
        let current = (currentVersionOverride ?? Self.currentVersion).trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let localCommit = currentCommitOverride ?? Self.currentCommit

        // 1. Primary: GitHub Releases JSON API (no version fingerprint in User-Agent; gated strictly on newer release tag)
        var req = URLRequest(url: Self.releasesAPIURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("JadeBamboo", forHTTPHeaderField: "User-Agent")

        if let (data, response) = try? await session.data(for: req),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           let release = try? JSONDecoder().decode(GitHubLatestRelease.self, from: data) {
            let latest = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            if Self.isVersion(latest, newerThan: current) {
                let candidateURL = URL(string: release.htmlURL)
                let safeURL: URL
                if let u = candidateURL,
                   u.scheme?.lowercased() == "https",
                   u.host?.lowercased() == "github.com",
                   u.path.hasPrefix("/acshameless/JadeBamboo/") {
                    safeURL = u
                } else {
                    safeURL = Self.releasesPageURL
                }
                return .updateAvailable(
                    latestVersion: latest,
                    latestCommit: nil,
                    releaseURL: safeURL,
                    releaseNotes: release.body ?? ""
                )
            }
            return .upToDate(currentVersion: current, commit: localCommit)
        }

        // 2. Fallback: Follow /releases/latest HTML redirect (zero API rate limits!)
        var htmlReq = URLRequest(url: Self.releasesPageURL)
        htmlReq.httpMethod = "HEAD"
        htmlReq.setValue("JadeBamboo", forHTTPHeaderField: "User-Agent")

        if let (_, response) = try? await session.data(for: htmlReq),
           let finalURL = response.url {
            let parts = finalURL.path.split(separator: "/")
            if let tagIdx = parts.firstIndex(of: "tag"), tagIdx + 1 < parts.count {
                let latest = String(parts[tagIdx + 1]).trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                if Self.isVersion(latest, newerThan: current) {
                    return .updateAvailable(latestVersion: latest, latestCommit: nil, releaseURL: finalURL, releaseNotes: "")
                }
                return .upToDate(currentVersion: current, commit: localCommit)
            }
        }

        return .failed(L10n.t("update_failed"))
    }

    private struct SemVer {
        let core: [Int]
        let prerelease: [String]

        init?(_ raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let withoutPrefix = (trimmed.hasPrefix("v") || trimmed.hasPrefix("V")) ? String(trimmed.dropFirst()) : trimmed
            // Strip build metadata (+...)
            let withoutBuild = withoutPrefix.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? withoutPrefix
            let parts = withoutBuild.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let coreParts = parts[0].split(separator: ".", omittingEmptySubsequences: false)
            guard !coreParts.isEmpty else { return nil }
            var nums: [Int] = []
            nums.reserveCapacity(coreParts.count)
            for p in coreParts {
                guard !p.isEmpty, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p) else {
                    return nil
                }
                nums.append(n)
            }
            self.core = nums
            if parts.count > 1, !parts[1].isEmpty {
                self.prerelease = parts[1].split(separator: ".").map(String.init)
            } else {
                self.prerelease = []
            }
        }
    }

    /// SemVer 2.0.0 compliant comparison (core numeric tuples + prerelease precedence; ignores build metadata).
    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        guard let a = SemVer(candidate), let b = SemVer(current) else {
            return false
        }
        let count = max(a.core.count, b.core.count)
        for i in 0..<count {
            let av = i < a.core.count ? a.core[i] : 0
            let bv = i < b.core.count ? b.core[i] : 0
            if av != bv { return av > bv }
        }
        // Core versions equal: stable > prerelease
        if a.prerelease.isEmpty && b.prerelease.isEmpty { return false }
        if a.prerelease.isEmpty { return true }
        if b.prerelease.isEmpty { return false }

        let preCount = min(a.prerelease.count, b.prerelease.count)
        for i in 0..<preCount {
            let ap = a.prerelease[i]
            let bp = b.prerelease[i]
            if ap == bp { continue }
            let aNum = Int(ap)
            let bNum = Int(bp)
            switch (aNum, bNum) {
            case let (an?, bn?):
                return an > bn
            case (.some, .none):
                return false // numeric identifiers always have lower precedence than non-numeric
            case (.none, .some):
                return true
            case (.none, .none):
                return ap > bp
            }
        }
        return a.prerelease.count > b.prerelease.count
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
