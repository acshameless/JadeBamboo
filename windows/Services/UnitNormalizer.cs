using System.Text;
using System.Text.RegularExpressions;

namespace VoiceInput.Services;

/// <summary>
/// Deterministic, zero-latency technical unit normalizer and literal span protector (parity with macOS).
/// Converts spoken Chinese/mixed engineering quantities ("一百兆赫兹" -> "100 MHz", "两个G内存" -> "2 GB 内存",
/// "十到二十毫秒" -> "10–20 ms", "百分之五" -> "5%") while strictly preserving 5G/5G-A, URLs, paths, and CLI commands.
/// </summary>
public static class UnitNormalizer
{
    private static readonly (string Spoken, string Symbol)[] UnitMap =
    [
        ("千兆比特每秒", "Gbps"), ("兆比特每秒", "Mbps"), ("千比特每秒", "kbps"),
        ("吉比特每秒", "Gbps"), ("比特每秒", "bps"), ("每秒比特", "bps"),
        ("吉字节每秒", "GB/s"), ("兆字节每秒", "MB/s"), ("千字节每秒", "KB/s"),
        ("字节每秒", "B/s"), ("帧每秒", "fps"),
        ("千兆赫兹", "GHz"), ("太赫兹", "THz"), ("吉赫兹", "GHz"), ("兆赫兹", "MHz"), ("千赫兹", "kHz"),
        ("分贝毫瓦", "dBm"), ("吉字节", "GB"), ("太字节", "TB"), ("兆字节", "MB"), ("千字节", "KB"),
        ("吉赫", "GHz"), ("兆赫", "MHz"), ("千赫", "kHz"), ("赫兹", "Hz"),
        ("毫秒", "ms"), ("微秒", "μs"), ("纳秒", "ns"),
        ("分贝", "dB"), ("千瓦", "kW"), ("毫瓦", "mW"),
        ("毫伏", "mV"), ("微伏", "μV"), ("毫安", "mA"), ("微安", "μA")
    ];

    private static readonly string[] StorageKeywords = ["内存", "显存", "硬盘", "存储", "空间", "容量", "流量", "文件", "磁盘", "RAM", "VRAM", "SSD"];
    private static readonly string[] RadioKeywords = ["频", "通信", "网络", "基站", "制式", "信号", "技术", "载波", "波段", "天线", "标准", "时代", "手机", "带宽", "宽带", "速率", "网速", "赫兹", "-A", "A"];

    private static readonly Regex[] LiteralRegexes =
    [
        new Regex(@"`[^`]+`", RegexOptions.Compiled),
        new Regex(@"""[^""]+""", RegexOptions.Compiled),
        new Regex(@"“[^”]+”", RegexOptions.Compiled),
        new Regex(@"「[^」]+」", RegexOptions.Compiled),
        new Regex(@"https?://[^\s，。！？；、]+", RegexOptions.Compiled),
        new Regex(@"[A-Za-z]:\\[^\s，。！？；、]+", RegexOptions.Compiled),
        new Regex(@"(?<![A-Za-z0-9_])(?:/[A-Za-z0-9._~-]+){2,}", RegexOptions.Compiled),
        new Regex(@"(?<![A-Za-z0-9_])(?:git|curl|docker|kubectl|npm|npx|pnpm|yarn|cargo|dotnet|swift|brew|python3?|pip3?|pytest|ssh|scp|sudo|chmod|rm|ls|cd)\s+[^，。！？；、\n]+", RegexOptions.Compiled),
        new Regex(@"(?<!\S)--?[A-Za-z][A-Za-z0-9_-]*", RegexOptions.Compiled)
    ];

    private const string CnNum = "[0-9零〇一二两三四五六七八九十百千万亿点.]";

    private static readonly Regex PercentRegex = new($"百分之({CnNum}{{1,14}})", RegexOptions.Compiled);
    private static readonly Regex VersionRegex = new($@"(?<![A-Za-z0-9_第几])({CnNum}{{1,10}})\s*(版本|版)(?![A-Za-z0-9_])", RegexOptions.Compiled);
    private static readonly Regex MeasureRegex = new(
        $@"(?<![A-Za-z0-9_第几])({CnNum}{{1,18}})(?:\s*(?:到|至|~|～|-)\s*({CnNum}{{1,18}}))?\s*(?:个\s*)?({string.Join("|", UnitMap.Select(u => Regex.Escape(u.Spoken)))}|[Gg])(?![A-Za-z0-9_])",
        RegexOptions.Compiled);

    public static string Normalize(string text)
    {
        if (string.IsNullOrEmpty(text)) return text;
        var result = NormalizePercentages(text);
        result = NormalizeVersions(result);
        result = NormalizeMeasurements(result);
        return result;
    }

    private static string NormalizeVersions(string text)
    {
        var spans = LiteralSpans(text);
        var matches = VersionRegex.Matches(text);
        if (matches.Count == 0) return text;
        var sb = new StringBuilder(text);
        for (int i = matches.Count - 1; i >= 0; i--)
        {
            var m = matches[i];
            if (OverlapsAny(m.Index, m.Length, spans)) continue;
            var raw = m.Groups[1].Value;
            if (!raw.Contains('点') && !raw.Contains('.')) continue;
            var num = ParseNumber(raw);
            if (num == null) continue;
            var suffix = m.Groups[2].Value;
            sb.Remove(m.Index, m.Length);
            sb.Insert(m.Index, $"{num} {suffix}");
        }
        return sb.ToString();
    }

    private static List<(int Start, int End)> LiteralSpans(string text)
    {
        var spans = new List<(int, int)>();
        foreach (var rx in LiteralRegexes)
        {
            foreach (Match m in rx.Matches(text))
            {
                spans.Add((m.Index, m.Index + m.Length));
            }
        }
        return spans;
    }

    private static bool OverlapsAny(int start, int length, List<(int Start, int End)> spans)
    {
        int end = start + length;
        foreach (var s in spans)
        {
            if (start < s.End && end > s.Start) return true;
        }
        return false;
    }

    private static string NormalizePercentages(string text)
    {
        var spans = LiteralSpans(text);
        var matches = PercentRegex.Matches(text);
        if (matches.Count == 0) return text;

        var sb = new StringBuilder(text);
        for (int i = matches.Count - 1; i >= 0; i--)
        {
            var m = matches[i];
            if (OverlapsAny(m.Index, m.Length, spans)) continue;
            var num = ParseNumber(m.Groups[1].Value);
            if (num == null) continue;
            sb.Remove(m.Index, m.Length);
            sb.Insert(m.Index, $"{num}%");
        }
        return sb.ToString();
    }

    private static string NormalizeMeasurements(string text)
    {
        var spans = LiteralSpans(text);
        var matches = MeasureRegex.Matches(text);
        if (matches.Count == 0) return text;

        var sb = new StringBuilder(text);
        for (int i = matches.Count - 1; i >= 0; i--)
        {
            var m = matches[i];
            if (OverlapsAny(m.Index, m.Length, spans)) continue;
            var firstVal = ParseNumber(m.Groups[1].Value);
            if (firstVal == null) continue;

            string? secondVal = null;
            if (m.Groups[2].Success)
            {
                secondVal = ParseNumber(m.Groups[2].Value);
                if (secondVal == null) continue;
            }

            var unitRaw = m.Groups[3].Value;
            string symbol;
            if (unitRaw is "G" or "g")
            {
                int bStart = Math.Max(0, m.Index - 12);
                string before = text[bStart..m.Index];
                int aEnd = Math.Min(text.Length, m.Index + m.Length + 12);
                string after = text[(m.Index + m.Length)..aEnd];

                bool looksRadio = RadioKeywords.Any(k => after.StartsWith(k) || after.Contains(k) || before.Contains(k));
                bool looksStorage = m.Value.Contains('个') || StorageKeywords.Any(k => before.Contains(k) || after.Contains(k));
                if (looksRadio || !looksStorage) continue;
                symbol = "GB";
            }
            else
            {
                var found = UnitMap.FirstOrDefault(u => u.Spoken == unitRaw);
                if (string.IsNullOrEmpty(found.Symbol)) continue;
                symbol = found.Symbol;
            }

            string replacement = secondVal != null ? $"{firstVal}–{secondVal} {symbol}" : $"{firstVal} {symbol}";
            sb.Remove(m.Index, m.Length);
            sb.Insert(m.Index, replacement);
        }
        return sb.ToString();
    }

    private static string? ParseNumber(string raw)
    {
        var trimmed = raw.Trim();
        if (string.IsNullOrEmpty(trimmed)) return null;
        if (trimmed.All(c => (c >= '0' && c <= '9') || c == '.'))
        {
            return trimmed.Count(c => c == '.') <= 1 && trimmed != "." ? trimmed : null;
        }
        var parts = trimmed.Replace('.', '点').Split('点');
        if (parts.Length > 2) return null;
        var intVal = ParseChineseInt(parts[0]);
        if (intVal == null) return null;
        if (parts.Length == 1) return intVal.Value.ToString();

        var frac = new StringBuilder();
        foreach (var ch in parts[1])
        {
            var d = Digit(ch);
            if (d == null) return null;
            frac.Append(d.Value);
        }
        return frac.Length > 0 ? $"{intVal.Value}.{frac}" : null;
    }

    private static int? Digit(char c) => c switch
    {
        '0' or '零' or '〇' => 0, '1' or '一' => 1, '2' or '二' or '两' => 2,
        '3' or '三' => 3, '4' or '四' => 4, '5' or '五' => 5,
        '6' or '六' => 6, '7' or '七' => 7, '8' or '八' => 8, '9' or '九' => 9,
        _ => null
    };

    private static long? ParseChineseInt(string s)
    {
        if (string.IsNullOrEmpty(s)) return null;
        if (long.TryParse(s, out var direct)) return direct;
        bool hasUnit = s.IndexOfAny(['十', '百', '千', '万', '亿']) >= 0;
        if (!hasUnit) return s.Length == 1 ? Digit(s[0]) : null;

        long total = 0, section = 0;
        int cur = 0;
        bool hasCur = false;
        foreach (var ch in s)
        {
            var d = Digit(ch);
            if (d != null)
            {
                if (hasCur && d != 0) return null;
                cur = d.Value;
                hasCur = true;
            }
            else
            {
                switch (ch)
                {
                    case '十': section += (hasCur ? cur : 1) * 10; cur = 0; hasCur = false; break;
                    case '百': if (!hasCur || cur == 0) return null; section += cur * 100; cur = 0; hasCur = false; break;
                    case '千': if (!hasCur || cur == 0) return null; section += cur * 1000; cur = 0; hasCur = false; break;
                    case '万': section += hasCur ? cur : 0; if (section == 0) return null; total += section * 10_000; section = 0; cur = 0; hasCur = false; break;
                    case '亿': section += hasCur ? cur : 0; if (section == 0) return null; total += section * 100_000_000; section = 0; cur = 0; hasCur = false; break;
                    default: return null;
                }
            }
        }
        return total + section + (hasCur ? cur : 0);
    }
}
