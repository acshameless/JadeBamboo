using System.Text;
using System.Text.RegularExpressions;

namespace VoiceInput.Services;

/// <summary>
/// Zero-latency script-aware smart punctuator for Chinese, Japanese, Korean, English & French (parity with macOS).
/// Uses 4-way script detection, loops across all non-overlapping Chinese pause connectors,
/// avoids false '?' on declarative embedded clauses and English imperatives/exclamatives.
/// </summary>
public static class SmartPunctuator
{
    private enum ScriptKind { Chinese, Japanese, Korean, Latin }

    private const string TerminalChars = "。？！.?!…；;：:";

    private static readonly string[] ZhQuestionSuffixes =
    {
        "吗", "呢", "么", "对吧", "是吧", "好吗", "行吗", "可以吗", "对不对", "是不是",
        "有没有", "能不能", "好不好", "行不行", "懂了吗", "明白吗", "知道吗"
    };

    private static readonly string[] ZhQuestionKeywords =
    {
        "为什么", "怎么", "怎样", "什么", "哪里", "哪儿", "哪个", "多少", "几个", "几岁",
        "是不是", "能不能", "可不可以", "有没有", "是否", "难道", "到底"
    };

    private static readonly string[] ZhDeclarativeQuestionFrames =
    {
        "我知道", "不知道", "我明白", "不明白", "告诉我", "问我", "问了", "无论", "不管", "不论",
        "看看", "确认一下", "查一下", "了解一下", "决定", "记得", "忘了"
    };

    private static readonly string[] ZhExclamationSuffixes =
    {
        "太棒了", "太好了", "真厉害", "真不错", "太爽了", "太赞了", "天哪", "哇塞", "加油"
    };

    private static readonly string[] ZhPauseConnectors =
    {
        "也就是说", "还有就是", "就是说", "如果说", "比方说", "比如说", "不过呢",
        "然后", "但是", "不过", "所以", "另外", "而且", "其实", "同时", "最后", "总之"
    };

    private static readonly string[] JaQuestionSuffixes =
    {
        "でしょうか", "ですか", "ますか", "か", "かな", "かしら", "っけ"
    };

    private static readonly string[] KoQuestionSuffixes =
    {
        "습니까", "입니까", "인가요", "할까요", "을까요", "ㄹ까요", "까요", "나요", "던가요",
        "어때요", "어때", "뭔가요", "뭐예요", "할까", "을까", "일까"
    };

    private static readonly string[] EnQuestionPrefixes =
    {
        "what ", "what's ", "what’s ", "why ", "how ", "where ", "where's ", "where’s ",
        "when ", "who ", "who's ", "who’s ", "which ",
        "is ", "are ", "was ", "were ", "do ", "does ", "did ",
        "can ", "could ", "would ", "will ", "should ", "have ", "has "
    };

    private static readonly string[] EnNonQuestionPrefixes =
    {
        "have a ", "have an ", "have fun", "have some ", "have patience", "have faith", "have to ",
        "what a ", "what an ", "how nice", "how great", "how wonderful",
        "how to ", "what i ", "what we ", "what they ", "what he ", "what she ", "what you need ",
        "when i ", "when we ", "when they ", "when you ", "where i ", "where we ", "why i ", "why we "
    };

    private static readonly string[] FrQuestionPrefixes =
    {
        "pourquoi ", "comment ", "où ", "quand ", "combien ",
        "est-ce que ", "est-ce qu'", "est-ce qu’",
        "qu'est-ce que ", "qu'est-ce qu'", "qu’est-ce que ", "qu’est-ce qu’",
        "quel ", "quelle ", "quels ", "quelles ", "qui est",
        "avez-vous ", "êtes-vous ", "pouvez-vous ", "voulez-vous ", "savez-vous ",
        "faut-il ", "y a-t-il ", "peut-on ", "as-tu ", "es-tu ", "peux-tu ", "veux-tu "
    };

    public static string Punctuate(string raw)
    {
        var text = (raw ?? "").Trim();
        if (string.IsNullOrEmpty(text)) return "";

        switch (DetectScript(text))
        {
            case ScriptKind.Chinese:
                text = JoinPauseLines(text, "，");
                text = InsertChineseConnectorCommas(text);
                if (!TerminalChars.Contains(text[^1]))
                {
                    if (ZhQuestionSuffixes.Any(text.EndsWith) ||
                        (ZhQuestionKeywords.Any(text.Contains) && !ZhDeclarativeQuestionFrames.Any(text.Contains)))
                        text += "？";
                    else if (ZhExclamationSuffixes.Any(text.EndsWith))
                        text += "！";
                    else
                        text += "。";
                }
                break;

            case ScriptKind.Japanese:
                text = JoinPauseLines(text, "、");
                if (!TerminalChars.Contains(text[^1]))
                {
                    text += JaQuestionSuffixes.Any(text.EndsWith) ? "？" : "。";
                }
                break;

            case ScriptKind.Korean:
                text = JoinPauseLines(text, ", ");
                text = Regex.Replace(text, @"[ \t]+", " ");
                if (!TerminalChars.Contains(text[^1]))
                {
                    text += KoQuestionSuffixes.Any(text.EndsWith) ? "?" : ".";
                }
                break;

            case ScriptKind.Latin:
                text = Regex.Replace(text, @"\s+", " ");
                if (!TerminalChars.Contains(text[^1]))
                {
                    var lower = text.ToLowerInvariant();
                    bool isQuestion = FrQuestionPrefixes.Any(lower.StartsWith) ||
                        (EnQuestionPrefixes.Any(lower.StartsWith) && !EnNonQuestionPrefixes.Any(lower.StartsWith));
                    text += isQuestion ? "?" : ".";
                }
                break;
        }
        return text;
    }

    private static ScriptKind DetectScript(string text)
    {
        bool hasKana = false, hasHangul = false, hasHanzi = false;
        foreach (char c in text)
        {
            if (c >= 0x3040 && c <= 0x30FF) hasKana = true;
            else if ((c >= 0xAC00 && c <= 0xD7AF) || (c >= 0x1100 && c <= 0x11FF)) hasHangul = true;
            else if (c >= 0x4E00 && c <= 0x9FFF) hasHanzi = true;
        }
        if (hasHangul) return ScriptKind.Korean;
        if (hasKana) return ScriptKind.Japanese;
        if (hasHanzi) return ScriptKind.Chinese;
        return ScriptKind.Latin;
    }

    private static string JoinPauseLines(string text, string separator)
    {
        var lines = text.Replace("\r\n", "\n")
            .Split('\n', StringSplitOptions.RemoveEmptyEntries)
            .Select(s => s.Trim())
            .Where(s => s.Length > 0)
            .ToArray();
        if (lines.Length <= 1) return text;

        var sb = new StringBuilder();
        for (int i = 0; i < lines.Length; i++)
        {
            var seg = lines[i];
            sb.Append(seg);
            if (i < lines.Length - 1)
            {
                char last = seg[^1];
                if (!TerminalChars.Contains(last) && last != '，' && last != ',' && last != '、')
                {
                    sb.Append(separator);
                }
            }
        }
        return sb.ToString();
    }

    private static string InsertChineseConnectorCommas(string text)
    {
        if (text.Length < 14) return text;
        foreach (var conn in ZhPauseConnectors)
        {
            int pos = 0;
            while (pos < text.Length)
            {
                int idx = text.IndexOf(conn, pos, StringComparison.Ordinal);
                if (idx < 0) break;
                if (idx >= 5 && !"，。？！、；：,.?!;: \n".Contains(text[idx - 1]))
                {
                    text = text.Insert(idx, "，");
                    pos = idx + 1 + conn.Length;
                }
                else
                {
                    pos = idx + conn.Length;
                }
            }
        }
        return text;
    }
}
