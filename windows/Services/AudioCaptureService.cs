using System.IO;
using NAudio.Wave;

namespace VoiceInput.Services;

public sealed record AudioInputDevice(int DeviceNumber, string Name);

/// <summary>
/// Captures 16kHz mono 16-bit PCM audio via NAudio with session-generation isolation (I4-WIN-P1-02),
/// disconnect error handling (I6-LIFE-P2-03), 110s/120s duration cap alerts (WIN-P3-04),
/// VAD silence trimming, and DC/HPF/AGC speech enhancement matching macOS (I3-PAR-P1-01).
/// </summary>
public sealed class AudioCaptureService : IDisposable
{
    public const int TargetSampleRate = 16_000;
    public const int MaxBufferedSamples = TargetSampleRate * 120;      // 120s hard cap
    public const int WarningBufferedSamples = TargetSampleRate * 110;  // 110s warning (10s remaining)

    public event Action<double>? OnAudioLevel;
    public event Action<int>? OnDurationWarning;
    public event Action? OnBufferCapReached;
    public event Action<string>? OnCaptureError;

    private readonly object _lock = new();
    private WaveInEvent? _waveIn;
    private readonly List<short> _samples = new(capacity: 16_000 * 10);
    private bool _isRecording;
    private long _sessionGeneration;
    private bool _didWarnBufferCap;
    private bool _didHitBufferCap;

    public static IReadOnlyList<AudioInputDevice> GetInputDevices()
    {
        var list = new List<AudioInputDevice> { new(-1, "System Default Microphone") };
        try
        {
            int count = WaveInEvent.DeviceCount;
            for (int i = 0; i < count; i++)
            {
                var caps = WaveInEvent.GetCapabilities(i);
                list.Add(new AudioInputDevice(i, caps.ProductName));
            }
        }
        catch { }
        return list;
    }

    public void Start(int deviceNumber = -1)
    {
        WaveInEvent? oldWaveIn;
        long gen;
        lock (_lock)
        {
            oldWaveIn = DetachLocked();
            gen = ++_sessionGeneration;
        }
        DisposeWaveInSafe(oldWaveIn);

        var newWaveIn = new WaveInEvent
        {
            WaveFormat = new WaveFormat(TargetSampleRate, 16, 1),
            BufferMilliseconds = 32
        };
        if (deviceNumber >= 0 && deviceNumber < WaveInEvent.DeviceCount)
        {
            newWaveIn.DeviceNumber = deviceNumber;
        }

        newWaveIn.DataAvailable += (sender, e) => HandleDataAvailable(gen, e);
        newWaveIn.RecordingStopped += (sender, e) => HandleRecordingStopped(gen, e);

        lock (_lock)
        {
            if (_sessionGeneration != gen)
            {
                // Another Start/Cancel superseded us while constructing WaveInEvent
                DisposeWaveInSafe(newWaveIn);
                return;
            }
            _samples.Clear();
            _didWarnBufferCap = false;
            _didHitBufferCap = false;
            _waveIn = newWaveIn;
            _isRecording = true;
        }
        try
        {
            newWaveIn.StartRecording();
        }
        catch
        {
            lock (_lock)
            {
                if (_waveIn == newWaveIn)
                {
                    _waveIn = null;
                    _isRecording = false;
                }
            }
            DisposeWaveInSafe(newWaveIn);
            throw;
        }
    }

    /// Atomically snapshots and stops the current recording session without holding _lock during NAudio Dispose.
    public short[] StopAndCaptureRaw()
    {
        short[] raw;
        WaveInEvent? oldWaveIn;
        lock (_lock)
        {
            _sessionGeneration++;
            raw = _samples.ToArray();
            oldWaveIn = DetachLocked();
            _samples.Clear();
        }
        DisposeWaveInSafe(oldWaveIn);
        return raw;
    }

    public short[] StopAndTrim() => TrimSilence(StopAndCaptureRaw());

    public void Cancel()
    {
        WaveInEvent? oldWaveIn;
        lock (_lock)
        {
            _sessionGeneration++;
            oldWaveIn = DetachLocked();
            _samples.Clear();
        }
        DisposeWaveInSafe(oldWaveIn);
    }

    private WaveInEvent? DetachLocked()
    {
        _isRecording = false;
        var w = _waveIn;
        _waveIn = null;
        return w;
    }

    private static void DisposeWaveInSafe(WaveInEvent? waveIn)
    {
        if (waveIn == null) return;
        try { waveIn.StopRecording(); } catch { }
        try { waveIn.Dispose(); } catch { }
    }

    private void HandleRecordingStopped(long generation, StoppedEventArgs e)
    {
        bool unexpected = false;
        lock (_lock)
        {
            if (_sessionGeneration == generation && _isRecording && e.Exception != null)
            {
                _isRecording = false;
                unexpected = true;
            }
        }
        if (unexpected && e.Exception != null)
        {
            OnCaptureError?.Invoke($"Microphone disconnected: {e.Exception.Message}");
        }
    }

    private void HandleDataAvailable(long generation, WaveInEventArgs e)
    {
        int sampleCount = e.BytesRecorded / 2;
        if (sampleCount <= 0) return;

        double sumSq = 0;
        bool triggerWarn = false;
        bool triggerCap = false;

        lock (_lock)
        {
            if (!_isRecording || _sessionGeneration != generation) return;
            for (int i = 0; i < e.BytesRecorded; i += 2)
            {
                short sample = BitConverter.ToInt16(e.Buffer, i);
                if (_samples.Count < MaxBufferedSamples)
                {
                    _samples.Add(sample);
                }
                else if (!_didHitBufferCap)
                {
                    _didHitBufferCap = true;
                    triggerCap = true;
                }
                double norm = sample / 32768.0;
                sumSq += norm * norm;
            }
            if (!_didWarnBufferCap && _samples.Count >= WarningBufferedSamples)
            {
                _didWarnBufferCap = true;
                triggerWarn = true;
            }
        }

        double rms = Math.Sqrt(sumSq / sampleCount);
        double db = 20.0 * Math.Log10(Math.Max(rms, 1e-6));
        double level = Math.Clamp((db + 52.0) / 40.0, 0.0, 1.0);
        OnAudioLevel?.Invoke(level);
        if (triggerWarn) OnDurationWarning?.Invoke(10);
        if (triggerCap) OnBufferCapReached?.Invoke();
    }

    /// <summary>
    /// Speech enhancement matching macOS FastPCMAudioRecorder.enhanceSpeechForASR (I3-PAR-P1-01):
    /// 1) DC offset removal, 2) 1st-order 80 Hz high-pass rumble filter, 3) RMS AGC to -16 dBFS + soft limiter.
    /// </summary>
    public static short[] EnhanceSpeechForASR(short[] samples, int sampleRate = TargetSampleRate)
    {
        if (samples.Length == 0) return samples;
        var buf = new double[samples.Length];

        // 1. Remove DC bias
        double sum = 0;
        for (int i = 0; i < samples.Length; i++) sum += samples[i];
        double mean = sum / samples.Length;

        // 2. First-order 80 Hz high-pass filter: y[n] = alpha * (y[n-1] + x[n] - x[n-1])
        double rc = 1.0 / (2.0 * Math.PI * 80.0);
        double dt = 1.0 / Math.Max(sampleRate, 8000);
        double alpha = rc / (rc + dt);
        double prevX = 0, prevY = 0;
        double sumSq = 0;

        for (int i = 0; i < samples.Length; i++)
        {
            double x = (samples[i] - mean) / 32768.0;
            double y = alpha * (prevY + x - prevX);
            prevX = x;
            prevY = y;
            buf[i] = y;
            sumSq += y * y;
        }

        // 3. RMS Automatic Gain Control targeting ~0.16 RMS (-16 dBFS), clamped to [0.5x, 6.0x]
        double rms = Math.Sqrt(sumSq / samples.Length);
        double gain = rms > 1e-4 ? Math.Clamp(0.16 / rms, 0.5, 6.0) : 1.0;

        var output = new short[samples.Length];
        for (int i = 0; i < samples.Length; i++)
        {
            double scaled = buf[i] * gain;
            // Soft tanh limiter above ±0.90 to prevent harsh hard-clipping artifacts
            if (Math.Abs(scaled) > 0.90)
            {
                scaled = Math.Sign(scaled) * (0.90 + 0.095 * Math.Tanh((Math.Abs(scaled) - 0.90) / 0.095));
            }
            output[i] = (short)Math.Clamp(Math.Round(scaled * 32767.0), short.MinValue, short.MaxValue);
        }
        return output;
    }

    /// <summary>
    /// Fast integer-arithmetic VAD silence trimmer preserving 350ms natural padding.
    /// </summary>
    public static short[] TrimSilence(short[] samples, double rmsThreshold = 85.0, int paddingMs = 350)
    {
        int frameSize = TargetSampleRate / 50; // 20ms
        if (samples.Length < frameSize) return Array.Empty<short>();

        long thresholdSq = (long)(rmsThreshold * rmsThreshold) * frameSize;
        int firstSpeech = -1, lastSpeech = -1;
        int totalFrames = samples.Length / frameSize;
        for (int f = 0; f < totalFrames; f++)
        {
            int start = f * frameSize;
            long sumSq = 0;
            for (int i = 0; i < frameSize; i++)
            {
                long v = samples[start + i];
                sumSq += v * v;
            }
            if (sumSq >= thresholdSq)
            {
                if (firstSpeech < 0) firstSpeech = f;
                lastSpeech = f;
            }
        }

        if (firstSpeech < 0) return Array.Empty<short>();

        int pad = (TargetSampleRate * paddingMs) / 1000;
        int startIdx = Math.Max(0, firstSpeech * frameSize - pad);
        int endIdx = Math.Min(samples.Length, (lastSpeech + 1) * frameSize + pad);
        return samples[startIdx..endIdx];
    }

    public static byte[] EncodeWav(short[] samples, int sampleRate = TargetSampleRate)
    {
        using var ms = new MemoryStream(44 + samples.Length * 2);
        using var writer = new BinaryWriter(ms);
        int dataSize = samples.Length * 2;
        writer.Write("RIFF"u8);
        writer.Write(36 + dataSize);
        writer.Write("WAVE"u8);
        writer.Write("fmt "u8);
        writer.Write(16);
        writer.Write((short)1);
        writer.Write((short)1);
        writer.Write(sampleRate);
        writer.Write(sampleRate * 2);
        writer.Write((short)2);
        writer.Write((short)16);
        writer.Write("data"u8);
        writer.Write(dataSize);
        foreach (var s in samples) writer.Write(s);
        return ms.ToArray();
    }

    public void Dispose() => Cancel();
}
