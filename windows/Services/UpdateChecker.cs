using System.Net;
using System.Net.Http;
using System.Reflection;
using System.Text.Json;

namespace VoiceInput.Services;

public enum UpdateCheckKind
{
    UpToDate,
    UpdateAvailable,
    Failed
}

public sealed record UpdateCheckResult(
    UpdateCheckKind Kind,
    string CurrentVersion,
    string? LatestVersion,
    string? ReleaseUrl,
    string? Message
);

/// <summary>
/// Zero-telemetry GitHub Releases update checker with SemVer 2.0.0 precedence and zero-quota redirect fallback (I2-GTM-P1-03).
/// </summary>
public sealed class UpdateChecker : IDisposable
{
    public const string ReleasesApiUrl = "https://api.github.com/repos/acshameless/JadeBamboo/releases/latest";
    public const string ReleasesPageUrl = "https://github.com/acshameless/JadeBamboo/releases/latest";

    private readonly HttpClient _http;
    private readonly bool _ownsHttp;

    public static string CurrentVersion
    {
        get
        {
            var attr = Assembly.GetEntryAssembly()?.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
            if (!string.IsNullOrWhiteSpace(attr))
            {
                return attr.Split('+')[0].TrimStart('v', 'V');
            }
            var v = Assembly.GetEntryAssembly()?.GetName().Version;
            return v != null ? $"{v.Major}.{v.Minor}.{Math.Max(0, v.Build)}" : "0.9.1";
        }
    }

    public UpdateChecker(HttpClient? httpClient = null)
    {
        if (httpClient != null)
        {
            _http = httpClient;
            _ownsHttp = false;
        }
        else
        {
            _http = new HttpClient(new SocketsHttpHandler
            {
                AutomaticDecompression = DecompressionMethods.All,
                AllowAutoRedirect = true
            })
            {
                Timeout = TimeSpan.FromSeconds(10)
            };
            _ownsHttp = true;
        }
    }

    public async Task<UpdateCheckResult> CheckForUpdatesAsync(string? currentOverride = null, CancellationToken ct = default)
    {
        var current = (currentOverride ?? CurrentVersion).Trim().TrimStart('v', 'V');

        // 1. Primary: GitHub Releases JSON API (no version fingerprint in User-Agent)
        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, ReleasesApiUrl);
            req.Headers.TryAddWithoutValidation("Accept", "application/vnd.github+json");
            req.Headers.TryAddWithoutValidation("User-Agent", "JadeBamboo");
            using var resp = await _http.SendAsync(req, ct);
            if (resp.IsSuccessStatusCode)
            {
                var body = await resp.Content.ReadAsStringAsync(ct);
                using var doc = JsonDocument.Parse(body);
                if (doc.RootElement.TryGetProperty("tag_name", out var tagProp))
                {
                    var latest = (tagProp.GetString() ?? "").Trim().TrimStart('v', 'V');
                    if (IsVersionNewer(latest, current))
                    {
                        var rawUrl = doc.RootElement.TryGetProperty("html_url", out var urlProp) ? urlProp.GetString() : null;
                        var safeUrl = IsAllowedReleaseUrl(rawUrl) ? rawUrl! : ReleasesPageUrl;
                        return new UpdateCheckResult(UpdateCheckKind.UpdateAvailable, current, latest, safeUrl, null);
                    }
                    return new UpdateCheckResult(UpdateCheckKind.UpToDate, current, latest, ReleasesPageUrl, null);
                }
            }
        }
        catch { /* fall through to zero-quota redirect check */ }

        // 2. Fallback: Follow /releases/latest redirect (zero API quota limits)
        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Head, ReleasesPageUrl);
            req.Headers.TryAddWithoutValidation("User-Agent", "JadeBamboo");
            using var resp = await _http.SendAsync(req, ct);
            var finalUri = resp.RequestMessage?.RequestUri;
            if (finalUri != null && IsAllowedReleaseUrl(finalUri.AbsoluteUri))
            {
                var segments = finalUri.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries);
                int tagIdx = Array.IndexOf(segments, "tag");
                if (tagIdx >= 0 && tagIdx + 1 < segments.Length)
                {
                    var latest = segments[tagIdx + 1].TrimStart('v', 'V');
                    if (IsVersionNewer(latest, current))
                    {
                        return new UpdateCheckResult(UpdateCheckKind.UpdateAvailable, current, latest, finalUri.AbsoluteUri, null);
                    }
                    return new UpdateCheckResult(UpdateCheckKind.UpToDate, current, latest, finalUri.AbsoluteUri, null);
                }
            }
        }
        catch (Exception ex)
        {
            return new UpdateCheckResult(UpdateCheckKind.Failed, current, null, null, ex.Message);
        }

        return new UpdateCheckResult(UpdateCheckKind.Failed, current, null, null, "Could not reach GitHub Releases.");
    }

    public static bool IsAllowedReleaseUrl(string? url)
    {
        if (string.IsNullOrWhiteSpace(url) || !Uri.TryCreate(url, UriKind.Absolute, out var uri))
            return false;
        return uri.Scheme.Equals("https", StringComparison.OrdinalIgnoreCase) &&
               uri.Host.Equals("github.com", StringComparison.OrdinalIgnoreCase) &&
               uri.AbsolutePath.StartsWith("/acshameless/JadeBamboo/", StringComparison.Ordinal);
    }

    /// SemVer 2.0.0 comparator (core numeric comparison + prerelease precedence, ignores +build metadata).
    public static bool IsVersionNewer(string candidate, string current)
    {
        var a = ParseSemVer(candidate);
        var b = ParseSemVer(current);
        int coreLen = Math.Max(a.Core.Length, b.Core.Length);
        for (int i = 0; i < coreLen; i++)
        {
            int va = i < a.Core.Length ? a.Core[i] : 0;
            int vb = i < b.Core.Length ? b.Core[i] : 0;
            if (va != vb) return va > vb;
        }
        // Core equal: release (no prerelease) > prerelease
        if (a.Prerelease.Length == 0 && b.Prerelease.Length == 0) return false;
        if (a.Prerelease.Length == 0) return true;
        if (b.Prerelease.Length == 0) return false;

        int preLen = Math.Min(a.Prerelease.Length, b.Prerelease.Length);
        for (int i = 0; i < preLen; i++)
        {
            var pa = a.Prerelease[i];
            var pb = b.Prerelease[i];
            if (pa == pb) continue;
            bool aNum = int.TryParse(pa, out int na);
            bool bNum = int.TryParse(pb, out int nb);
            if (aNum && bNum) return na > nb;
            if (aNum) return false; // numeric < alphanumeric per SemVer 2.0.0
            if (bNum) return true;
            return string.CompareOrdinal(pa, pb) > 0;
        }
        return a.Prerelease.Length > b.Prerelease.Length;
    }

    private readonly record struct SemVer(int[] Core, string[] Prerelease);

    private static SemVer ParseSemVer(string raw)
    {
        var clean = (raw ?? "").Trim().TrimStart('v', 'V');
        int plus = clean.IndexOf('+');
        if (plus >= 0) clean = clean[..plus];

        string corePart = clean;
        string[] prerelease = Array.Empty<string>();
        int dash = clean.IndexOf('-');
        if (dash >= 0)
        {
            corePart = clean[..dash];
            prerelease = clean[(dash + 1)..].Split('.', StringSplitOptions.RemoveEmptyEntries);
        }

        var core = corePart
            .Split('.', StringSplitOptions.RemoveEmptyEntries)
            .Select(p => int.TryParse(p, out int n) ? n : 0)
            .ToArray();
        return new SemVer(core, prerelease);
    }

    public void Dispose()
    {
        if (_ownsHttp) _http.Dispose();
    }
}
