using System.IO;
using VoiceInput.Models;
using VoiceInput.Services;
using Xunit;

namespace JadeBamboo.Windows.Tests;

public class WindowsRegressionAndChaosTests
{
    [Fact]
    public void JD001_TextInjector_SendInputStructSizeMatchesWin32ABI()
    {
        int expected = IntPtr.Size == 8 ? 40 : 28;
        Assert.Equal(expected, TextInjector.InputStructSize);
    }

    [Fact]
    public void JD010_SmartPunctuator_FiveLanguagesMultilineAndDeclarativeGuards()
    {
        // Chinese multiline + question/exclamation + embedded declarative guard + multi-connector commas
        Assert.Equal("第一句。第二句。", SmartPunctuator.Punctuate("第一句。\n第二句"));
        Assert.Equal("你好，世界。", SmartPunctuator.Punctuate("你好，\n世界"));
        Assert.Equal("今天开会，明天发布。", SmartPunctuator.Punctuate("今天开会\n明天发布"));
        Assert.Equal("这是测试吗？", SmartPunctuator.Punctuate("这是测试吗"));
        Assert.Equal("我不知道为什么会这样。", SmartPunctuator.Punctuate("我不知道为什么会这样"));

        string multi = SmartPunctuator.Punctuate("因为时间紧张所以我们先发版但是明天继续优化");
        Assert.Contains("，所以", multi);
        Assert.Contains("，但是", multi);
        Assert.EndsWith("。", multi);

        // Japanese
        Assert.Equal("今日はいい天気ですか？", SmartPunctuator.Punctuate("今日はいい天気ですか"));
        Assert.Equal("音声入力はとても便利です。", SmartPunctuator.Punctuate("音声入力はとても便利です"));

        // Korean
        Assert.Equal("오늘 날씨가 어때요?", SmartPunctuator.Punctuate("오늘 날씨가 어때요"));
        Assert.Equal("이 기능은 정말 편리합니다.", SmartPunctuator.Punctuate("이 기능은 정말 편리합니다"));

        // English + French
        Assert.Equal("what time is it?", SmartPunctuator.Punctuate("what time is it"));
        Assert.Equal("what a wonderful morning.", SmartPunctuator.Punctuate("what a wonderful morning"));
        Assert.Equal("est-ce que tu viens demain?", SmartPunctuator.Punctuate("est-ce que tu viens demain"));
        Assert.Equal("bonjour tout le monde.", SmartPunctuator.Punctuate("bonjour tout le monde"));
    }

    [Fact]
    public void JD011_JD042_UnitNormalizer_ZeroBareHundredRadioAndLiterals()
    {
        Assert.Equal("主频100 MHz", UnitNormalizer.Normalize("主频一百兆赫兹"));
        Assert.Equal("主频105 MHz", UnitNormalizer.Normalize("主频一百零五兆赫兹"));
        Assert.Equal("缓存1024 MB", UnitNormalizer.Normalize("缓存一千零二十四兆字节"));
        Assert.Equal("延迟10–20 ms", UnitNormalizer.Normalize("延迟十到二十毫秒"));
        Assert.Equal("需要2 GB内存", UnitNormalizer.Normalize("需要两个G内存"));
        Assert.Equal("A方案配8 GB内存", UnitNormalizer.Normalize("A方案配8G内存"));
        Assert.Equal("升级到3.5 版本", UnitNormalizer.Normalize("升级到三点五版本"));
        Assert.Equal("准确率99.5%", UnitNormalizer.Normalize("准确率百分之九十九点五"));
        Assert.Equal("完成度100%", UnitNormalizer.Normalize("完成度百分之百"));
        Assert.Equal("测试5G基站和5G-A网络", UnitNormalizer.Normalize("测试5G基站和5G-A网络"));

        // Literal protection parity with macOS (curly quotes, corner brackets, Unix paths, CLI)
        string protectedText = "检查「测试5G」和“一百兆赫兹”以及 /usr/local/bin/test 和 git commit -m 两个G";
        Assert.Equal(protectedText, UnitNormalizer.Normalize(protectedText));
        string dotnetCmd = "运行 dotnet build 一百兆赫兹";
        Assert.Equal(dotnetCmd, UnitNormalizer.Normalize(dotnetCmd));
    }

    [Fact]
    public void JD4001_JD048_PrivateHostAndSSRFMetadataValidation()
    {
        Assert.True(ASRService.IsPrivateOrLoopbackHost("localhost"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("127.0.0.1"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("::1"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("10.0.0.5"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("172.16.0.1"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("172.31.255.254"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("192.168.1.50"));

        // Spoofed DNS names, octal IPv4, and link-local/cloud metadata MUST be rejected
        Assert.False(ASRService.IsPrivateOrLoopbackHost("10.evil.com"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("192.168.attacker.cn"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("10.1.1.1.evil.com"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("evil.local"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("172.32.0.1"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("8.8.8.8"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("0177.0.0.1"));
        Assert.True(ASRService.IsBlockedLinkLocalOrMetadataHost("169.254.169.254"));
        Assert.True(ASRService.IsBlockedLinkLocalOrMetadataHost("fe80::1"));

        Assert.Throws<InvalidOperationException>(() => ASRService.ValidateEndpoint("http://10.evil.com/v1", "/audio/transcriptions"));
        Assert.Throws<InvalidOperationException>(() => ASRService.ValidateEndpoint("https://169.254.169.254/latest", "/chat/completions"));
        _ = ASRService.ValidateEndpoint("http://192.168.1.50:8080/v1", "/audio/transcriptions");
        _ = ASRService.ValidateEndpoint("https://api.deepseek.com/v1", "/chat/completions");
    }

    [Fact]
    public void I4WIN_HotkeyStateMachine_AltGrSafeAndNoSetHotkeyClobber()
    {
        var sm = new HotkeyStateMachine(PushToTalkKey.RightCtrl);

        // Press and hold RightCtrl
        var down = sm.ProcessKey(HotkeyStateMachine.VK_RCONTROL, isDownMsg: true, isUpMsg: false, isInjected: false, timestampMs: 1000);
        Assert.Equal(HotkeyAction.Down, down.Action);
        Assert.True(sm.IsDown);

        // Unrelated settings save with SAME hotkey must NOT clobber active recording (I4-WIN-P1-01)
        Assert.False(sm.SetHotkey(PushToTalkKey.RightCtrl));
        Assert.True(sm.IsDown);

        var up = sm.ProcessKey(HotkeyStateMachine.VK_RCONTROL, isDownMsg: false, isUpMsg: true, isInjected: false, timestampMs: 1500);
        Assert.Equal(HotkeyAction.Up, up.Action);
        Assert.False(sm.IsDown);

        // AltGr layout / LCONTROL+RMENU chord must NEVER be suppressed (WIN-P1-18)
        sm.SetHotkey(PushToTalkKey.RightAlt);
        _ = sm.ProcessKey(HotkeyStateMachine.VK_LCONTROL, isDownMsg: true, isUpMsg: false, isInjected: false, timestampMs: 2000);
        var altGrDown = sm.ProcessKey(HotkeyStateMachine.VK_RMENU, isDownMsg: true, isUpMsg: false, isInjected: false, timestampMs: 2005);
        Assert.Equal(HotkeyAction.None, altGrDown.Action);
        Assert.False(altGrDown.SuppressEvent);
    }

    [Fact]
    public void I3PAR_AudioEnhanceSpeechForASR_RemovesDCAndBoostsQuietSpeech()
    {
        var quietWithDc = new short[3200];
        for (int i = 0; i < quietWithDc.Length; i++)
        {
            double t = i / 16000.0;
            quietWithDc[i] = (short)(3000.0 + Math.Sin(2.0 * Math.PI * 440.0 * t) * 400.0);
        }

        var enhanced = AudioCaptureService.EnhanceSpeechForASR(quietWithDc);
        Assert.Equal(quietWithDc.Length, enhanced.Length);
        double meanAfter = Math.Abs(enhanced.Select(s => (double)s).Average());
        Assert.True(meanAfter < 150.0, $"Expected DC removed, got mean {meanAfter}");
        int peakAfter = enhanced.Max(s => Math.Abs((int)s));
        Assert.True(peakAfter > 1000 && peakAfter <= short.MaxValue);
    }

    [Fact]
    public void I6LLM_LLMRefiner_ConservationInvariantsAndInstantTermCorrections()
    {
        // Valid tech-term fix
        Assert.True(LLMRefiner.IsConservative("配森和杰森", "Python 和 JSON"));
        // Rejects URL drop, numeral alteration, negation flip, short expansion, and code fences
        Assert.False(LLMRefiner.IsConservative("打开 https://example.com/api 查看", "打开网站查看"));
        Assert.False(LLMRefiner.IsConservative("明天转账 5000 元", "明天转账 500 元"));
        Assert.False(LLMRefiner.IsConservative("不要删除数据库", "要删除数据库"));
        Assert.False(LLMRefiner.IsConservative("do not deploy now", "deploy now"));
        Assert.False(LLMRefiner.IsConservative("你好", "这是一段超长的不合逻辑的自动扩写回复内容超过了保守阈值限制"));
        Assert.False(LLMRefiner.IsConservative("写脚本", "```python\nprint(1)\n```"));

        // Instant term corrections preserve person names
        Assert.Equal("用Python写一个Markdown工具", LLMRefiner.ApplyInstantTermCorrections("用配森写一个码克当工具"));
        Assert.Equal("用Claude写代码", LLMRefiner.ApplyInstantTermCorrections("用克劳德写代码"));
        Assert.Equal("克劳德·莫奈是画家", LLMRefiner.ApplyInstantTermCorrections("克劳德·莫奈是画家"));

        // Whisper repetition loop collapse
        Assert.Equal("谢谢大家", ASRService.CleanTranscript("谢谢大家谢谢大家谢谢大家谢谢大家"));
        Assert.Equal("", ASRService.CleanTranscript("Thanks for watching!"));
    }

    [Fact]
    public void I2WIN_AppSettings_CorruptBackupNullHistoryAndThreadSafeSnapshot()
    {
        var tempDir = Path.Combine(Path.GetTempPath(), $"jb-win-test-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        try
        {
            // 1. Corrupt settings.json quarantined to .corrupt.bak
            var corruptPath = Path.Combine(tempDir, "corrupt.json");
            File.WriteAllText(corruptPath, "{broken json");
            var recovered = AppSettings.LoadFrom(corruptPath);
            Assert.True(recovered.WasCorruptReset);
            Assert.True(File.Exists(corruptPath + ".corrupt.bak"));

            // 2. "History": null must NOT throw NRE
            var nullHistPath = Path.Combine(tempDir, "nullhist.json");
            File.WriteAllText(nullHistPath, """{"History": null, "LanguageCode": "zh"}""");
            var settings = AppSettings.LoadFrom(nullHistPath);
            settings.AddHistory("Python", "LocalWhisper", "zh", 120, rawText: "配森");
            var snap = settings.GetHistorySnapshot();
            Assert.Single(snap);
            Assert.Equal("Python", snap[0].Text);
            Assert.Equal("配森", snap[0].RawText);
            Assert.True(snap[0].HasDistinctRawText);

            // Saved JSON must NOT contain plaintext "History" array (DPAPI encrypted instead)
            var savedJson = File.ReadAllText(nullHistPath);
            Assert.DoesNotContain("\"History\"", savedJson);

            // ClearHistory empties snapshot cleanly
            settings.ClearHistory();
            Assert.Empty(settings.GetHistorySnapshot());
        }
        finally
        {
            try { Directory.Delete(tempDir, recursive: true); } catch { }
        }
    }

    [Fact]
    public void I2GTM_UpdateChecker_SemVer20PrecedenceAndOriginGuard()
    {
        Assert.True(UpdateChecker.IsVersionNewer("0.9.10", "0.9.2"));
        Assert.True(UpdateChecker.IsVersionNewer("1.0.0", "1.0.0-rc.1"));
        Assert.True(UpdateChecker.IsVersionNewer("1.0.0-beta.2", "1.0.0-beta.1"));
        Assert.False(UpdateChecker.IsVersionNewer("1.0.0-rc.1", "1.0.0"));
        Assert.False(UpdateChecker.IsVersionNewer("0.9.1+build.99", "0.9.1"));
        Assert.False(UpdateChecker.IsVersionNewer("0.9.1", "0.9.1"));

        Assert.True(UpdateChecker.IsAllowedReleaseUrl("https://github.com/acshameless/JadeBamboo/releases/tag/v0.9.2"));
        Assert.False(UpdateChecker.IsAllowedReleaseUrl("https://evil.example.com/acshameless/JadeBamboo/releases"));
        Assert.False(UpdateChecker.IsAllowedReleaseUrl("http://github.com/acshameless/JadeBamboo/releases/latest"));
    }

    [Fact]
    public void I2WIN_AppProfileGuardAndCredentialManagers()
    {
        Assert.True(AppProfileGuard.IsProcessNameTerminalOrIde("WindowsTerminal"));
        Assert.True(AppProfileGuard.IsProcessNameTerminalOrIde("zed"));
        Assert.True(AppProfileGuard.IsProcessNameTerminalOrIde("windsurf"));
        Assert.True(AppProfileGuard.IsProcessNameDocOrMail("EXCEL"));
        Assert.True(AppProfileGuard.IsProcessNameDocOrMail("notion"));
        Assert.False(AppProfileGuard.IsProcessNameTerminalOrIde("WeChat"));
        Assert.True(TextInjector.IsBlockedCredentialProcessName("1Password"));
        Assert.True(TextInjector.IsBlockedCredentialProcessName("CredentialUIBroker"));
    }

    [Fact]
    public void JD013_JD4003_Chaos_ConcurrentCancelAndServerShutdownNeverDeadlock()
    {
        using var audio = new AudioCaptureService();
        using var asr = new ASRService();

        var tasks = new List<Task>();
        for (int i = 0; i < 16; i++)
        {
            tasks.Add(Task.Run(() =>
            {
                for (int j = 0; j < 50; j++)
                {
                    audio.Cancel();
                    _ = AudioCaptureService.TrimSilence(new short[3200]);
                    asr.ShutdownLocalServer();
                }
            }));
        }
        bool completedInTime = Task.WaitAll(tasks.ToArray(), TimeSpan.FromSeconds(10));
        Assert.True(completedInTime, "Concurrent audio cancel & ASR server shutdown must never deadlock.");
    }
}
