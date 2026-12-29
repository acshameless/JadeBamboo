using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using VoiceInput.Models;

namespace VoiceInput.Services;

/// <summary>
/// Unified Windows ASR engine supporting Top 3 benchmark models:
/// #1 Qwen3-ASR (Alibaba DashScope), #2 Local Whisper Large v3 Turbo (whisper-server.exe / whisper-cli.exe
/// with Win32 Job Object orphan protection, health-probe startup, and 45s timeout),
/// and #3 Ultra-Fast Cloud (SiliconFlow SenseVoiceSmall / Groq / OpenAI / Custom).
/// </summary>
public sealed class ASRService : IDisposable
{
    public const string LocalModelFilename = "ggml-large-v3-turbo-q5_0.bin";
    public const string ExpectedLocalModelSha256 = "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2";
    private const long MinimumModelSizeBytes = 500_000_000L;
    private const long RequiredFreeSpaceBytes = 1_100_000_000L; // ~1.1 GB safety margin for 547 MB model

    // Separate HttpClients: cloud uses adaptive per-request CTS; local whisper-server allows up to 120s on CPU-only PCs (I4-WIN-P2-04).
    private readonly HttpClient _cloudHttp = new(new SocketsHttpHandler
    {
        PooledConnectionLifetime = TimeSpan.FromMinutes(5),
        AutomaticDecompression = DecompressionMethods.All,
        AllowAutoRedirect = false
    }) { Timeout = Timeout.InfiniteTimeSpan };

    private readonly HttpClient _localHttp = new(new SocketsHttpHandler
    {
        PooledConnectionLifetime = TimeSpan.FromMinutes(5),
        AutomaticDecompression = DecompressionMethods.All,
        AllowAutoRedirect = false
    }) { Timeout = TimeSpan.FromSeconds(120) };

    private readonly object _serverLock = new();
    private Process? _serverProcess;
    private IntPtr _serverJobHandle = IntPtr.Zero;
    private int _serverPort = 18181;
    private System.Threading.Timer? _idleSleepTimer;
    private long _timerGeneration;

    // Win32 Job Object P/Invoke so whisper-server.exe is automatically killed if JadeBamboo crashes (WIN-P3-05)
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateJobObjectW(IntPtr lpJobAttributes, string? lpName);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetInformationJobObject(IntPtr hJob, int infoType, IntPtr lpJobObjectInfo, uint cbJobObjectInfoLength);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool AssignProcessToJobObject(IntPtr hJob, IntPtr hProcess);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CloseHandle(IntPtr hObject);

    private const int JobObjectExtendedLimitInformation = 9;
    private const uint JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x2000;

    [StructLayout(LayoutKind.Sequential)]
    private struct JOBOBJECT_BASIC_LIMIT_INFORMATION
    {
        public long PerProcessUserTimeLimit;
        public long PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize;
        public UIntPtr MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass;
        public uint SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IO_COUNTERS
    {
        public ulong ReadOperationCount;
        public ulong WriteOperationCount;
        public ulong OtherOperationCount;
        public ulong ReadTransferCount;
        public ulong WriteTransferCount;
        public ulong OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION
    {
        public JOBOBJECT_BASIC_LIMIT_INFORMATION BasicLimitInformation;
        public IO_COUNTERS IoInfo;
        public UIntPtr ProcessMemoryLimit;
        public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed;
        public UIntPtr PeakJobMemoryUsed;
    }

    public static string LocalModelPath => Path.Combine(AppSettings.ModelsDir, LocalModelFilename);

    public static string? FindWhisperServer()
    {
        var baseDir = AppContext.BaseDirectory;
        foreach (var path in new[]
        {
            Path.Combine(baseDir, "whisper-server.exe"),
            Path.Combine(AppSettings.AppDataDir, "whisper-server.exe"),
            Path.Combine(AppSettings.LegacyAppDataDir, "whisper-server.exe")
        })
        {
            if (File.Exists(path)) return path;
        }
        return null;
    }

    /// Searches ONLY trusted application directories — never relative CWD (I4-WIN-P3-01).
    public static string? FindWhisperCli()
    {
        var baseDir = AppContext.BaseDirectory;
        var candidates = new[]
        {
            Path.Combine(baseDir, "whisper-cli.exe"),
            Path.Combine(AppSettings.AppDataDir, "whisper-cli.exe"),
            Path.Combine(AppSettings.LegacyAppDataDir, "whisper-cli.exe")
        };
        foreach (var path in candidates)
        {
            if (File.Exists(path)) return path;
        }
        return null;
    }

    public void ShutdownLocalServer(long? expectedGeneration = null)
    {
        System.Threading.Timer? oldTimer;
        Process? oldProc;
        IntPtr oldJob;
        lock (_serverLock)
        {
            if (expectedGeneration.HasValue && expectedGeneration.Value != _timerGeneration)
                return;
            _timerGeneration++;
            oldTimer = _idleSleepTimer;
            _idleSleepTimer = null;
            oldProc = _serverProcess;
            _serverProcess = null;
            oldJob = _serverJobHandle;
            _serverJobHandle = IntPtr.Zero;
        }
        try { oldTimer?.Dispose(); } catch { }
        if (oldProc != null)
        {
            try { if (!oldProc.HasExited) oldProc.Kill(entireProcessTree: true); } catch { }
            try { oldProc.Dispose(); } catch { }
        }
        if (oldJob != IntPtr.Zero)
        {
            try { CloseHandle(oldJob); } catch { }
        }
    }

    public void Dispose()
    {
        ShutdownLocalServer();
        _cloudHttp.Dispose();
        _localHttp.Dispose();
    }

    public static bool IsLocalModelInstalled()
    {
        if (!File.Exists(LocalModelPath)) return false;
        return new FileInfo(LocalModelPath).Length >= MinimumModelSizeBytes;
    }

    public static string GetDownloadUrl(ModelDownloadSource source) => source switch
    {
        ModelDownloadSource.ModelScope => $"https://modelscope.cn/models/iceCream2025/whisper.cpp/resolve/master/{LocalModelFilename}",
        ModelDownloadSource.HFMirror => $"https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/{LocalModelFilename}",
        ModelDownloadSource.HuggingFace => $"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/{LocalModelFilename}",
        _ => $"https://modelscope.cn/models/iceCream2025/whisper.cpp/resolve/master/{LocalModelFilename}"
    };

    public async Task DownloadLocalModelAsync(
        ModelDownloadSource source,
        IProgress<(double progress, double receivedMB, double totalMB)> progress,
        CancellationToken ct)
    {
        Directory.CreateDirectory(AppSettings.ModelsDir);

        // Pre-flight free disk space check (I3-RES-P1-01)
        try
        {
            var root = Path.GetPathRoot(AppSettings.ModelsDir);
            if (!string.IsNullOrEmpty(root))
            {
                var drive = new DriveInfo(root);
                if (drive.IsReady && drive.AvailableFreeSpace < RequiredFreeSpaceBytes)
                {
                    double availMB = drive.AvailableFreeSpace / 1_048_576.0;
                    throw new InvalidOperationException($"Insufficient disk space ({availMB:0} MB free; at least 1100 MB required).");
                }
            }
        }
        catch (InvalidOperationException) { throw; }
        catch { /* non-fatal if DriveInfo unavailable on UNC/sandbox */ }

        var sources = source switch
        {
            ModelDownloadSource.ModelScope => new[] { ModelDownloadSource.ModelScope, ModelDownloadSource.HFMirror, ModelDownloadSource.HuggingFace },
            ModelDownloadSource.HFMirror => new[] { ModelDownloadSource.HFMirror, ModelDownloadSource.ModelScope, ModelDownloadSource.HuggingFace },
            _ => new[] { ModelDownloadSource.HuggingFace, ModelDownloadSource.HFMirror, ModelDownloadSource.ModelScope }
        };

        Exception? lastError = null;
        foreach (var src in sources)
        {
            var tempPath = LocalModelPath + ".download";
            try
            {
                using var dlHttp = new HttpClient { Timeout = TimeSpan.FromMinutes(30) };
                using var resp = await dlHttp.GetAsync(GetDownloadUrl(src), HttpCompletionOption.ResponseHeadersRead, ct);
                resp.EnsureSuccessStatusCode();

                long total = resp.Content.Headers.ContentLength ?? 574_000_000L;
                await using var input = await resp.Content.ReadAsStreamAsync(ct);
                await using (var output = File.Create(tempPath))
                {
                    var buffer = new byte[81920];
                    long received = 0;
                    int read;
                    while ((read = await input.ReadAsync(buffer, ct)) > 0)
                    {
                        await output.WriteAsync(buffer.AsMemory(0, read), ct);
                        received += read;
                        progress.Report((Math.Clamp((double)received / total, 0, 0.99), received / 1_048_576.0, total / 1_048_576.0));
                    }
                }

                // Verify SHA-256 integrity against official ggerganov/whisper.cpp hash before accepting (WIN-P3-06 invariant)
                await using (var verifyStream = File.OpenRead(tempPath))
                {
                    var hashBytes = await SHA256.HashDataAsync(verifyStream, ct);
                    var actualSha = Convert.ToHexString(hashBytes).ToLowerInvariant();
                    if (!string.Equals(actualSha, ExpectedLocalModelSha256, StringComparison.OrdinalIgnoreCase))
                    {
                        throw new InvalidOperationException($"SHA-256 checksum mismatch from {src} (got {actualSha[..12]}…), trying next mirror.");
                    }
                }

                File.Move(tempPath, LocalModelPath, overwrite: true);
                progress.Report((1.0, total / 1_048_576.0, total / 1_048_576.0));
                return;
            }
            catch (OperationCanceledException)
            {
                try { if (File.Exists(tempPath)) File.Delete(tempPath); } catch { }
                throw;
            }
            catch (Exception ex)
            {
                try { if (File.Exists(tempPath)) File.Delete(tempPath); } catch { }
                lastError = ex;
            }
        }
        throw lastError ?? new InvalidOperationException("Failed to download model from all mirrors.");
    }

    public async Task<string> TranscribeAsync(byte[] wavData, AppSettings settings, CancellationToken ct = default)
    {
        if (settings.Engine == ASREngine.LocalWhisper)
        {
            return await TranscribeLocalWhisperAsync(wavData, settings, ct);
        }
        return await TranscribeCloudAsync(wavData, settings.AsrBaseUrl, settings.GetAsrApiKey(), settings.AsrModel, settings.LanguageCode, ct);
    }

    /// Uses a 1.0s soft 440Hz tone so providers that reject sub-second silence still authenticate cleanly (WIN-P3-08).
    public async Task<string> TestCloudConnectionAsync(string baseUrl, string apiKey, string model, CancellationToken ct = default)
    {
        var tone = new short[AudioCaptureService.TargetSampleRate];
        for (int i = 0; i < tone.Length; i++)
        {
            tone[i] = (short)(Math.Sin(2.0 * Math.PI * 440.0 * i / AudioCaptureService.TargetSampleRate) * 600.0);
        }
        var testWav = AudioCaptureService.EncodeWav(tone);
        try
        {
            var text = await TranscribeCloudAsync(testWav, baseUrl, apiKey, model, "auto", ct);
            return string.IsNullOrWhiteSpace(text) ? "Endpoint reachable & authenticated" : text;
        }
        catch (InvalidOperationException ex) when (ex.Message.Contains("empty transcript", StringComparison.OrdinalIgnoreCase))
        {
            return "Endpoint reachable & authenticated";
        }
    }

    private async Task<HttpResponseMessage> SendCloudWithRetryAsync(
        Func<HttpRequestMessage> buildRequest,
        int timeoutSeconds,
        CancellationToken ct)
    {
        for (int attempt = 0; attempt < 2; attempt++)
        {
            using var req = buildRequest();
            using var linked = CancellationTokenSource.CreateLinkedTokenSource(ct);
            linked.CancelAfter(TimeSpan.FromSeconds(timeoutSeconds));
            HttpResponseMessage resp;
            try
            {
                resp = await _cloudHttp.SendAsync(req, linked.Token);
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested && attempt == 0)
            {
                await Task.Delay(500, ct);
                continue;
            }
            catch (HttpRequestException) when (attempt == 0)
            {
                await Task.Delay(500, ct);
                continue;
            }

            int code = (int)resp.StatusCode;
            if (attempt == 0 && (code == 429 || (code >= 500 && code <= 504)))
            {
                TimeSpan delay = TimeSpan.FromMilliseconds(800);
                if (resp.Headers.RetryAfter?.Delta is TimeSpan delta && delta > TimeSpan.Zero && delta <= TimeSpan.FromSeconds(5))
                {
                    delay = delta;
                }
                resp.Dispose();
                await Task.Delay(delay, ct);
                continue;
            }
            return resp;
        }
        throw new InvalidOperationException("ASR request failed after retry.");
    }

    private async Task<string> TranscribeCloudAsync(
        byte[] wavData,
        string baseUrl,
        string apiKey,
        string model,
        string languageCode,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(apiKey)) throw new InvalidOperationException("ASR API Key is empty.");
        if (string.IsNullOrWhiteSpace(model)) throw new InvalidOperationException("ASR Model is empty.");

        // Adaptive timeout scaled by audio duration (25s–120s, I4-WIN-P2-04)
        double audioSeconds = Math.Max(0.0, (wavData.Length - 44.0) / (AudioCaptureService.TargetSampleRate * 2.0));
        int timeoutSec = Math.Clamp((int)Math.Ceiling(25.0 + audioSeconds * 0.8), 25, 120);

        // Alibaba DashScope Qwen3-ASR uses OpenAI-compatible /chat/completions with data:audio/wav;base64, URI + asr_options.language (I4-WIN-P2-02)
        if (baseUrl.Contains("dashscope.aliyuncs.com", StringComparison.OrdinalIgnoreCase) &&
            model.Trim().StartsWith("qwen", StringComparison.OrdinalIgnoreCase))
        {
            var chatEndpoint = ValidateEndpoint(baseUrl, "/chat/completions");
            var audioDataUri = "data:audio/wav;base64," + Convert.ToBase64String(wavData);
            var payloadDict = new Dictionary<string, object>
            {
                ["model"] = model.Trim(),
                ["messages"] = new[]
                {
                    new
                    {
                        role = "user",
                        content = new object[]
                        {
                            new
                            {
                                type = "input_audio",
                                input_audio = new { data = audioDataUri, format = "wav" }
                            }
                        }
                    }
                }
            };
            if (!string.IsNullOrWhiteSpace(languageCode) && !languageCode.Equals("auto", StringComparison.OrdinalIgnoreCase))
            {
                payloadDict["extra_body"] = new { asr_options = new { language = languageCode } };
            }
            var jsonBody = JsonSerializer.Serialize(payloadDict);

            using var chatResp = await SendCloudWithRetryAsync(() =>
            {
                var r = new HttpRequestMessage(HttpMethod.Post, chatEndpoint)
                {
                    Content = new StringContent(jsonBody, Encoding.UTF8, "application/json")
                };
                r.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey.Trim());
                return r;
            }, timeoutSec, ct);

            var chatBody = await chatResp.Content.ReadAsStringAsync(ct);
            if (!chatResp.IsSuccessStatusCode)
                throw new InvalidOperationException($"ASR HTTP {(int)chatResp.StatusCode}: {SanitizeErrorBody(chatBody)}");

            try
            {
                using var chatDoc = JsonDocument.Parse(chatBody);
                var chatText = chatDoc.RootElement.GetProperty("choices")[0].GetProperty("message").GetProperty("content").GetString()?.Trim() ?? "";
                if (string.IsNullOrEmpty(chatText)) throw new InvalidOperationException("ASR returned empty transcript.");
                return chatText;
            }
            catch (InvalidOperationException) { throw; }
            catch
            {
                throw new InvalidOperationException("ASR returned malformed JSON response.");
            }
        }

        var endpoint = ValidateEndpoint(baseUrl, "/audio/transcriptions");
        using var resp = await SendCloudWithRetryAsync(() =>
        {
            var form = new MultipartFormDataContent();
            form.Add(new StringContent(model.Trim()), "model");
            form.Add(new StringContent("json"), "response_format");
            if (!string.IsNullOrWhiteSpace(languageCode) && !languageCode.Equals("auto", StringComparison.OrdinalIgnoreCase))
            {
                form.Add(new StringContent(languageCode), "language");
            }
            var fileContent = new ByteArrayContent(wavData);
            fileContent.Headers.ContentType = new MediaTypeHeaderValue("audio/wav");
            form.Add(fileContent, "file", "audio.wav");

            var req = new HttpRequestMessage(HttpMethod.Post, endpoint) { Content = form };
            req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey.Trim());
            return req;
        }, timeoutSec, ct);

        var body = await resp.Content.ReadAsStringAsync(ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException($"ASR HTTP {(int)resp.StatusCode}: {SanitizeErrorBody(body)}");

        try
        {
            using var doc = JsonDocument.Parse(body);
            var text = doc.RootElement.TryGetProperty("text", out var t) ? t.GetString()?.Trim() ?? "" : "";
            if (string.IsNullOrEmpty(text)) throw new InvalidOperationException("ASR returned empty transcript.");
            return text;
        }
        catch (InvalidOperationException) { throw; }
        catch
        {
            throw new InvalidOperationException("ASR returned malformed JSON response.");
        }
    }

    private async Task<string> TranscribeLocalWhisperAsync(byte[] wavData, AppSettings settings, CancellationToken ct)
    {
        if (!IsLocalModelInstalled()) throw new InvalidOperationException("Local Whisper model is not downloaded yet.");
        var lang = string.IsNullOrWhiteSpace(settings.LanguageCode) ? "auto" : settings.LanguageCode;

        // Fast path: resident whisper-server.exe on 127.0.0.1 with /health check (I6-FILE-P2-03, I4-WIN-P2-04)
        if (await EnsureWindowsServerReadyAsync(ct))
        {
            try
            {
                return await TranscribeViaResidentServerAsync(wavData, lang, settings.CustomVocabularyTerms, ct);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (TaskCanceledException)
            {
                // Do not double-decode via cold whisper-cli.exe if server timed out (I4-WIN-P2-04)
                throw new InvalidOperationException("Local Whisper server timed out on this audio clip.");
            }
            catch (HttpRequestException ex)
            {
                Trace.WriteLine($"JadeBamboo: whisper-server request failed ({ex.Message}); trying whisper-cli fallback.");
            }
        }

        var cli = FindWhisperCli() ?? throw new InvalidOperationException(
            "whisper-cli.exe / whisper-server.exe not found next to JadeBamboo.exe or in %LOCALAPPDATA%\\JadeBamboo.");

        var tempWav = Path.Combine(Path.GetTempPath(), $"jadebamboo-{Guid.NewGuid():N}.wav");
        try
        {
            await File.WriteAllBytesAsync(tempWav, wavData, ct);

            var psi = new ProcessStartInfo
            {
                FileName = cli,
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.UTF8
            };
            psi.ArgumentList.Add("-m"); psi.ArgumentList.Add(LocalModelPath);
            psi.ArgumentList.Add("-f"); psi.ArgumentList.Add(tempWav);
            psi.ArgumentList.Add("-l"); psi.ArgumentList.Add(lang);
            psi.ArgumentList.Add("-t"); psi.ArgumentList.Add(Math.Clamp(Environment.ProcessorCount / 2, 2, 4).ToString());
            psi.ArgumentList.Add("--flash-attn");
            psi.ArgumentList.Add("-bo"); psi.ArgumentList.Add("1");
            psi.ArgumentList.Add("-bs"); psi.ArgumentList.Add("1");
            // Keep temperature fallback enabled (removed -nf, I6-LLM-P1-01) so noisy clips don't loop infinitely
            psi.ArgumentList.Add("-sns");
            psi.ArgumentList.Add("--no-timestamps");
            psi.ArgumentList.Add("-nt");
            psi.ArgumentList.Add("-np");
            if (lang == "zh")
            {
                var vocab = string.Join("、", settings.CustomVocabularyTerms);
                var prompt = string.IsNullOrEmpty(vocab)
                    ? "以下是普通话语音输入，请输出简体中文并保留标点符号。"
                    : $"以下是普通话语音输入，常用词：{vocab}。";
                psi.ArgumentList.Add("--prompt");
                psi.ArgumentList.Add(prompt);
            }

            Process proc;
            try
            {
                proc = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start whisper-cli.exe.");
            }
            catch (Exception ex) when (ex is not InvalidOperationException)
            {
                throw new InvalidOperationException($"Failed to launch whisper-cli.exe: {ex.Message}");
            }

            using (proc)
            using (var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct))
            {
                timeoutCts.CancelAfter(TimeSpan.FromSeconds(45)); // I2-WIN-P2-05 bounded CLI timeout
                try
                {
                    var outTask = proc.StandardOutput.ReadToEndAsync(timeoutCts.Token);
                    var errTask = proc.StandardError.ReadToEndAsync(timeoutCts.Token);
                    await Task.WhenAll(outTask, errTask);
                    await proc.WaitForExitAsync(timeoutCts.Token);

                    if (proc.ExitCode != 0)
                    {
                        throw new InvalidOperationException($"Local Whisper failed: {SanitizeErrorBody(errTask.Result)}");
                    }
                    return CleanTranscript(outTask.Result);
                }
                catch (OperationCanceledException)
                {
                    try { if (!proc.HasExited) proc.Kill(entireProcessTree: true); } catch { }
                    if (ct.IsCancellationRequested) throw;
                    throw new InvalidOperationException("Local Whisper timed out after 45s.");
                }
            }
        }
        finally
        {
            try { if (File.Exists(tempWav)) File.Delete(tempWav); } catch { }
        }
    }

    private async Task<bool> EnsureWindowsServerReadyAsync(CancellationToken ct)
    {
        var serverBin = FindWhisperServer();
        if (serverBin == null) return false;

        System.Threading.Timer? oldTimer;
        Process? exitedProc = null;
        int port;
        bool justStarted = false;

        lock (_serverLock)
        {
            long gen = ++_timerGeneration;
            oldTimer = _idleSleepTimer;
            _idleSleepTimer = new System.Threading.Timer(_ => ShutdownLocalServer(gen), null, TimeSpan.FromMinutes(5), Timeout.InfiniteTimeSpan);

            if (_serverProcess != null && !_serverProcess.HasExited)
            {
                port = _serverPort;
            }
            else
            {
                exitedProc = _serverProcess;
                _serverProcess = null;
                if (_serverJobHandle != IntPtr.Zero)
                {
                    try { CloseHandle(_serverJobHandle); } catch { }
                    _serverJobHandle = IntPtr.Zero;
                }
                _serverPort = Random.Shared.Next(18100, 18199);
                port = _serverPort;

                var psi = new ProcessStartInfo
                {
                    FileName = serverBin,
                    UseShellExecute = false,
                    CreateNoWindow = true
                };
                psi.ArgumentList.Add("-m"); psi.ArgumentList.Add(LocalModelPath);
                psi.ArgumentList.Add("-l"); psi.ArgumentList.Add("auto");
                psi.ArgumentList.Add("--host"); psi.ArgumentList.Add("127.0.0.1");
                psi.ArgumentList.Add("--port"); psi.ArgumentList.Add(_serverPort.ToString());
                psi.ArgumentList.Add("-t"); psi.ArgumentList.Add(Math.Clamp(Environment.ProcessorCount / 2, 2, 4).ToString());
                psi.ArgumentList.Add("--flash-attn");
                psi.ArgumentList.Add("-bo"); psi.ArgumentList.Add("1");
                psi.ArgumentList.Add("-bs"); psi.ArgumentList.Add("1");
                // Temperature fallback enabled (removed -nf, I6-LLM-P1-01)
                psi.ArgumentList.Add("-nt");
                psi.ArgumentList.Add("-sns");

                try
                {
                    _serverProcess = Process.Start(psi);
                    if (_serverProcess != null)
                    {
                        _serverJobHandle = AttachKillOnCloseJob(_serverProcess);
                        justStarted = true;
                    }
                }
                catch (Exception ex)
                {
                    Trace.WriteLine($"JadeBamboo: Failed to start whisper-server.exe: {ex.Message}");
                    _serverProcess = null;
                }
            }
        }
        try { oldTimer?.Dispose(); } catch { }
        try { exitedProc?.Dispose(); } catch { }

        if (_serverProcess == null) return false;
        if (!justStarted) return true;

        // Wait up to 8s for /health or TCP readiness before sending audio (I6-FILE-P2-03)
        var deadline = DateTime.UtcNow.AddSeconds(8);
        while (DateTime.UtcNow < deadline && !ct.IsCancellationRequested)
        {
            if (_serverProcess == null || _serverProcess.HasExited) return false;
            try
            {
                using var probeCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                probeCts.CancelAfter(500);
                using var resp = await _localHttp.GetAsync($"http://127.0.0.1:{port}/health", probeCts.Token);
                if (resp.IsSuccessStatusCode || resp.StatusCode == HttpStatusCode.NotFound)
                {
                    return true;
                }
            }
            catch { }
            await Task.Delay(200, ct);
        }
        return _serverProcess != null && !_serverProcess.HasExited;
    }

    private static IntPtr AttachKillOnCloseJob(Process proc)
    {
        try
        {
            IntPtr job = CreateJobObjectW(IntPtr.Zero, null);
            if (job == IntPtr.Zero) return IntPtr.Zero;
            var info = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION
            {
                BasicLimitInformation = new JOBOBJECT_BASIC_LIMIT_INFORMATION
                {
                    LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
                }
            };
            int length = Marshal.SizeOf<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>();
            IntPtr ptr = Marshal.AllocHGlobal(length);
            try
            {
                Marshal.StructureToPtr(info, ptr, false);
                if (SetInformationJobObject(job, JobObjectExtendedLimitInformation, ptr, (uint)length) &&
                    AssignProcessToJobObject(job, proc.Handle))
                {
                    return job;
                }
            }
            finally
            {
                Marshal.FreeHGlobal(ptr);
            }
            CloseHandle(job);
        }
        catch { }
        return IntPtr.Zero;
    }

    private async Task<string> TranscribeViaResidentServerAsync(byte[] wavData, string lang, string[] customTerms, CancellationToken ct)
    {
        int port;
        lock (_serverLock) { port = _serverPort; }
        using var form = new MultipartFormDataContent();
        form.Add(new StringContent("json"), "response_format");
        form.Add(new StringContent("0.0"), "temperature");
        form.Add(new StringContent("0.2"), "temperature_inc"); // I6-LLM-P1-01 restore temperature fallback
        form.Add(new StringContent("false"), "translate");
        form.Add(new StringContent(lang), "language");
        if (lang == "zh")
        {
            var vocab = string.Join("、", customTerms);
            var prompt = string.IsNullOrEmpty(vocab) ? "以下是普通话语音输入，请输出简体中文并保留标点符号。" : $"以下是普通话语音输入，常用词：{vocab}。";
            form.Add(new StringContent(prompt), "prompt");
        }
        var fileContent = new ByteArrayContent(wavData);
        fileContent.Headers.ContentType = new MediaTypeHeaderValue("audio/wav");
        form.Add(fileContent, "file", "audio.wav");

        using var resp = await _localHttp.PostAsync($"http://127.0.0.1:{port}/inference", form, ct);
        resp.EnsureSuccessStatusCode();
        var body = await resp.Content.ReadAsStringAsync(ct);
        using var doc = JsonDocument.Parse(body);
        var text = doc.RootElement.TryGetProperty("text", out var t) ? t.GetString() ?? "" : "";
        return CleanTranscript(text);
    }

    private static readonly Regex TagHallucinationRegex = new(@"\[(?:BLANK_AUDIO|MUSIC|APPLAUSE|LAUGHTER|SILENCE)\]", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    private static readonly Regex RepetitionLoopRegex = new(@"(.{3,24}?)\1{3,}", RegexOptions.Compiled);

    private static readonly HashSet<string> ExactPhantomHallucinations = new(StringComparer.OrdinalIgnoreCase)
    {
        "thanks for watching!", "thanks for watching.", "thank you for watching!", "thank you for watching.",
        "please subscribe.", "ご視聴ありがとうございました。", "시청해주셔서 감사합니다.", "谢谢观看", "感谢收看"
    };

    public static string CollapseRepetitionLoops(string text)
    {
        if (string.IsNullOrEmpty(text) || text.Length < 12) return text;
        return RepetitionLoopRegex.Replace(text, "$1");
    }

    public static string CleanTranscript(string raw)
    {
        var cleaned = TagHallucinationRegex.Replace(raw ?? "", "")
            .Replace("(blank audio)", "", StringComparison.OrdinalIgnoreCase)
            .Trim();
        if (string.IsNullOrEmpty(cleaned) || ExactPhantomHallucinations.Contains(cleaned)) return "";
        return CollapseRepetitionLoops(cleaned).Trim();
    }

    private static string SanitizeErrorBody(string body)
    {
        var singleLine = (body ?? "").Replace('\r', ' ').Replace('\n', ' ').Trim();
        return singleLine.Length <= 160 ? singleLine : singleLine[..160] + "…";
    }

    public static bool IsBlockedLinkLocalOrMetadataHost(string host)
    {
        var h = (host ?? "").Trim().Trim('[', ']');
        if (string.IsNullOrEmpty(h)) return false;
        if (h.Equals("metadata.google.internal", StringComparison.OrdinalIgnoreCase)) return true;
        if (IPAddress.TryParse(h, out var ip))
        {
            if (ip.IsIPv4MappedToIPv6) ip = ip.MapToIPv4();
            var bytes = ip.GetAddressBytes();
            if (bytes.Length == 4)
            {
                return bytes[0] == 169 && bytes[1] == 254; // AWS/Azure/GCP IMDS & link-local
            }
            if (bytes.Length == 16)
            {
                return bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80; // fe80::/10
            }
        }
        return false;
    }

    public static bool IsPrivateOrLoopbackHost(string host)
    {
        var h = (host ?? "").Trim().Trim('[', ']');
        if (h.Equals("localhost", StringComparison.OrdinalIgnoreCase)) return true;
        // Reject leading-zero octal IPv4 forms like 0177.0.0.1
        if (h.Split('.').Any(seg => seg.Length > 1 && seg[0] == '0' && seg.All(char.IsDigit))) return false;
        if (IPAddress.TryParse(h, out var ip))
        {
            if (IPAddress.IsLoopback(ip)) return true;
            if (ip.IsIPv4MappedToIPv6) ip = ip.MapToIPv4();
            var bytes = ip.GetAddressBytes();
            if (bytes.Length == 4)
            {
                if (bytes[0] == 10) return true;
                if (bytes[0] == 127) return true;
                if (bytes[0] == 192 && bytes[1] == 168) return true;
                if (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) return true;
            }
        }
        return false;
    }

    public static Uri ValidateEndpoint(string baseUrl, string suffix)
    {
        var trimmed = (baseUrl ?? "").Trim().TrimEnd('/');
        if (string.IsNullOrEmpty(trimmed))
            throw new InvalidOperationException("API Base URL is empty.");
        var full = trimmed.EndsWith(suffix, StringComparison.OrdinalIgnoreCase) ? trimmed : trimmed + suffix;
        if (!Uri.TryCreate(full, UriKind.Absolute, out var uri))
            throw new InvalidOperationException("Invalid API Base URL.");
        if (IsBlockedLinkLocalOrMetadataHost(uri.Host))
            throw new InvalidOperationException("Link-local and cloud metadata addresses are blocked.");
        bool isLocalOrLan = IsPrivateOrLoopbackHost(uri.Host);
        if (uri.Scheme != Uri.UriSchemeHttps && !(uri.Scheme == Uri.UriSchemeHttp && isLocalOrLan))
            throw new InvalidOperationException("Remote API URL must use HTTPS (HTTP is only allowed for localhost or private RFC1918 IP endpoints).");
        return uri;
    }
}
