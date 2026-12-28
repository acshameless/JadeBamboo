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
    public void JD010_SmartPunctuator_JoinsMultilineCJKWithoutDoublePunctuation()
    {
        Assert.Equal("第一句。第二句。", SmartPunctuator.Punctuate("第一句。\n第二句"));
        Assert.Equal("你好，世界。", SmartPunctuator.Punctuate("你好，\n世界"));
        Assert.Equal("今天开会，明天发布。", SmartPunctuator.Punctuate("今天开会\n明天发布"));
        Assert.Equal("这是测试吗？", SmartPunctuator.Punctuate("这是测试吗"));
    }

    [Fact]
    public void JD011_JD042_UnitNormalizer_ProtectsLiteralsAndNormalizesVersions()
    {
        Assert.Equal("主频100 MHz", UnitNormalizer.Normalize("主频一百兆赫兹"));
        Assert.Equal("延迟10–20 ms", UnitNormalizer.Normalize("延迟十到二十毫秒"));
        Assert.Equal("需要2 GB内存", UnitNormalizer.Normalize("需要两个G内存"));
        Assert.Equal("升级到3.5 版本", UnitNormalizer.Normalize("升级到三点五版本"));
        Assert.Equal("准确率99.5%", UnitNormalizer.Normalize("准确率百分之九十九点五"));
        Assert.Equal("测试5G基站", UnitNormalizer.Normalize("测试5G基站"));

        // Literal protection parity with macOS (curly quotes, corner brackets, Unix paths, CLI)
        string protectedText = "检查「测试5G」和“一百兆赫兹”以及 /usr/local/bin/test 和 git commit -m 两个G";
        Assert.Equal(protectedText, UnitNormalizer.Normalize(protectedText));
    }

    [Fact]
    public void JD4001_JD048_PrivateHostValidation_RejectsSpoofedDNSHosts()
    {
        Assert.True(ASRService.IsPrivateOrLoopbackHost("localhost"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("127.0.0.1"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("::1"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("10.0.0.5"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("172.16.0.1"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("172.31.255.254"));
        Assert.True(ASRService.IsPrivateOrLoopbackHost("192.168.1.50"));

        // Spoofed DNS names with RFC1918 prefixes MUST be rejected
        Assert.False(ASRService.IsPrivateOrLoopbackHost("10.evil.com"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("192.168.attacker.cn"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("10.1.1.1.evil.com"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("evil.local"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("172.32.0.1"));
        Assert.False(ASRService.IsPrivateOrLoopbackHost("8.8.8.8"));

        Assert.Throws<InvalidOperationException>(() => ASRService.ValidateEndpoint("http://10.evil.com/v1", "/audio/transcriptions"));
        Assert.Throws<InvalidOperationException>(() => ASRService.ValidateEndpoint("http://192.168.attacker.cn/v1", "/chat/completions"));
        _ = ASRService.ValidateEndpoint("http://192.168.1.50:8080/v1", "/audio/transcriptions");
        _ = ASRService.ValidateEndpoint("https://api.deepseek.com/v1", "/chat/completions");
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
