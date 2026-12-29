using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.Win32;

namespace VoiceInput.Models;

public enum ASREngine
{
    Qwen3Cloud,
    LocalWhisper,
    FastCloud
}

public enum ModelDownloadSource
{
    ModelScope,
    HFMirror,
    HuggingFace
}

public enum PushToTalkKey
{
    RightAlt,
    RightCtrl,
    LeftCtrl,
    F13
}

public record DictationRecord(
    Guid Id,
    DateTime Timestamp,
    string Text,
    string EngineLabel,
    string LanguageLabel,
    int LatencyMs,
    string? RawText = null
)
{
    [JsonIgnore]
    public bool HasDistinctRawText =>
        !string.IsNullOrWhiteSpace(RawText) &&
        !string.Equals(RawText.Trim(), Text.Trim(), StringComparison.Ordinal);
}

public sealed class AppSettings
{
    private const string RunRegistryKeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string RunRegistryValueName = "JadeBamboo";

    public static AppSettings Shared { get; } = Load();

    /// Non-roaming local application data directory (DATA-P2-03, WIN-P2-05).
    public static readonly string AppDataDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "JadeBamboo"
    );

    /// Legacy v0.9.0 roaming directory migrated automatically on first launch.
    public static readonly string LegacyAppDataDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "VoiceInput"
    );

    public static readonly string ModelsDir = Path.Combine(AppDataDir, "Models");
    private static readonly string DefaultSettingsPath = Path.Combine(AppDataDir, "settings.json");

    public ASREngine Engine { get; set; } = ASREngine.Qwen3Cloud;
    public string LanguageCode { get; set; } = "auto"; // auto, zh, en, ja, ko, fr
    public PushToTalkKey Hotkey { get; set; } = PushToTalkKey.RightCtrl;
    public ModelDownloadSource DownloadSource { get; set; } = ModelDownloadSource.ModelScope;
    public int MicrophoneDeviceNumber { get; set; } = -1; // -1 = system default

    // Cloud ASR (Qwen3 / SiliconFlow / Groq / OpenAI / Custom)
    public string AsrBaseUrl { get; set; } = "https://dashscope.aliyuncs.com/compatible-mode/v1";
    public string AsrModel { get; set; } = "qwen3-asr-flash";
    public string EncryptedAsrApiKey { get; set; } = "";

    // LLM Refinement
    public bool LlmEnabled { get; set; } = false;
    public string LlmBaseUrl { get; set; } = "https://api.deepseek.com/v1";
    public string LlmModel { get; set; } = "deepseek-flash";
    public string EncryptedLlmApiKey { get; set; } = "";

    // Vocabulary, Privacy & UX
    public string CustomVocabulary { get; set; } = "";
    public bool SoundFeedbackEnabled { get; set; } = true;
    public bool AutoPressEnter { get; set; } = false;
    public bool SmartProfilesEnabled { get; set; } = true;
    public bool SmartPunctuationEnabled { get; set; } = true;
    public bool SaveDictationHistory { get; set; } = true;
    public bool SendVoiceProfileToLlm { get; set; } = false;
    public int HistoryLimit { get; set; } = 100;

    /// DPAPI-encrypted JSON blob storing dictation history at rest (I2-WIN-P1-03).
    public string EncryptedHistory { get; set; } = "";

    /// Legacy plaintext history field kept only for transparent one-time migration on load.
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public List<DictationRecord>? History { get; set; }

    [JsonIgnore]
    public bool WasCorruptReset { get; private set; }

    [JsonIgnore]
    private readonly List<DictationRecord> _historyCache = new();

    [JsonIgnore]
    private readonly object _saveLock = new();

    [JsonIgnore]
    private string _settingsPath = DefaultSettingsPath;

    /// Fired when non-history settings change (hotkey, engine, audio device, preferences).
    public event Action? SettingsChanged;

    /// Fired separately when dictation history changes so it never resets active hotkey state (WIN-P2-01).
    public event Action? HistoryChanged;

    public bool TryGetAsrApiKey(out string plain) => TryUnprotectSecret(EncryptedAsrApiKey, out plain);
    public string GetAsrApiKey() => TryGetAsrApiKey(out var plain) ? plain : "";

    public bool SetAsrApiKey(string plain)
    {
        var protectedVal = ProtectSecret(plain, out bool ok);
        if (ok) EncryptedAsrApiKey = protectedVal;
        return ok;
    }

    public bool TryGetLlmApiKey(out string plain) => TryUnprotectSecret(EncryptedLlmApiKey, out plain);
    public string GetLlmApiKey() => TryGetLlmApiKey(out var plain) ? plain : "";

    public bool SetLlmApiKey(string plain)
    {
        var protectedVal = ProtectSecret(plain, out bool ok);
        if (ok) EncryptedLlmApiKey = protectedVal;
        return ok;
    }

    public string[] CustomVocabularyTerms => (CustomVocabulary ?? "")
        .Split(new[] { ',', '，', '\n', '\r', ';', '；' }, StringSplitOptions.RemoveEmptyEntries)
        .Select(t => t.Trim())
        .Where(t => t.Length > 0)
        .ToArray();

    /// Thread-safe snapshot of dictation history (I2-WIN-P2-02).
    public IReadOnlyList<DictationRecord> GetHistorySnapshot()
    {
        lock (_saveLock)
        {
            return _historyCache.ToList();
        }
    }

    public void AddHistory(string text, string engineLabel, string langLabel, int latencyMs, string? rawText = null)
    {
        if (!SaveDictationHistory) return;
        var trimmed = (text ?? "").Trim();
        if (string.IsNullOrEmpty(trimmed)) return;
        var cleanRaw = string.IsNullOrWhiteSpace(rawText) ? null : rawText.Trim();
        int cap = Math.Clamp(HistoryLimit, 50, 500);
        lock (_saveLock)
        {
            _historyCache.Insert(0, new DictationRecord(
                Guid.NewGuid(),
                DateTime.Now,
                trimmed,
                engineLabel,
                langLabel,
                latencyMs,
                cleanRaw
            ));
            if (_historyCache.Count > cap)
            {
                _historyCache.RemoveRange(cap, _historyCache.Count - cap);
            }
            SaveLocked();
        }
        HistoryChanged?.Invoke();
    }

    public void DeleteHistory(Guid id)
    {
        bool removed;
        lock (_saveLock)
        {
            removed = _historyCache.RemoveAll(r => r.Id == id) > 0;
            if (removed) SaveLocked();
        }
        if (removed) HistoryChanged?.Invoke();
    }

    public void ClearHistory()
    {
        lock (_saveLock)
        {
            _historyCache.Clear();
            SaveLocked();
        }
        HistoryChanged?.Invoke();
    }

    public void EraseAllLocalData()
    {
        lock (_saveLock)
        {
            EncryptedAsrApiKey = "";
            EncryptedLlmApiKey = "";
            LlmEnabled = false;
            CustomVocabulary = "";
            AutoPressEnter = false;
            SmartProfilesEnabled = true;
            SmartPunctuationEnabled = true;
            SaveDictationHistory = true;
            SendVoiceProfileToLlm = false;
            _historyCache.Clear();
            EncryptedHistory = "";
            History = null;
            SaveLocked();
        }
        SettingsChanged?.Invoke();
        HistoryChanged?.Invoke();
    }

    public void Save()
    {
        lock (_saveLock)
        {
            SaveLocked();
        }
        SettingsChanged?.Invoke();
    }

    private void SaveLocked()
    {
        var dir = Path.GetDirectoryName(_settingsPath) ?? AppDataDir;
        Directory.CreateDirectory(dir);
        HistoryLimit = Math.Clamp(HistoryLimit, 50, 500);

        // Encrypt history at rest with Windows DPAPI (CurrentUser); never write plaintext History array.
        if (_historyCache.Count > 0)
        {
            var histJson = JsonSerializer.Serialize(_historyCache);
            var protectedHist = ProtectSecret(histJson, out bool ok);
            if (ok)
            {
                EncryptedHistory = protectedHist;
                History = null;
            }
        }
        else
        {
            EncryptedHistory = "";
            History = null;
        }

        var json = JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true });
        var tempPath = _settingsPath + ".tmp";
        File.WriteAllText(tempPath, json, Encoding.UTF8);
        File.Move(tempPath, _settingsPath, overwrite: true);
    }

    public static bool IsLaunchAtLoginEnabled()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunRegistryKeyPath, writable: false);
            var val = key?.GetValue(RunRegistryValueName) as string;
            return !string.IsNullOrWhiteSpace(val);
        }
        catch
        {
            return false;
        }
    }

    public static bool SetLaunchAtLogin(bool enabled)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunRegistryKeyPath, writable: true)
                ?? Registry.CurrentUser.CreateSubKey(RunRegistryKeyPath);
            if (key == null) return false;
            if (enabled)
            {
                var exePath = Environment.ProcessPath;
                if (string.IsNullOrWhiteSpace(exePath)) return false;
                key.SetValue(RunRegistryValueName, $"\"{exePath}\"");
            }
            else
            {
                key.DeleteValue(RunRegistryValueName, throwOnMissingValue: false);
            }
            return true;
        }
        catch (Exception ex)
        {
            System.Diagnostics.Trace.WriteLine($"JadeBamboo: SetLaunchAtLogin({enabled}) failed: {ex.Message}");
            return false;
        }
    }

    private static AppSettings Load()
    {
        try
        {
            Directory.CreateDirectory(AppDataDir);
            Directory.CreateDirectory(ModelsDir);
            MigrateFromLegacyRoamingIfNeeded();
        }
        catch (Exception ex)
        {
            System.Diagnostics.Trace.WriteLine($"JadeBamboo: Directory init/migration error: {ex.Message}");
        }
        return LoadFrom(DefaultSettingsPath);
    }

    private static void MigrateFromLegacyRoamingIfNeeded()
    {
        var legacySettings = Path.Combine(LegacyAppDataDir, "settings.json");
        if (!File.Exists(DefaultSettingsPath) && File.Exists(legacySettings))
        {
            try
            {
                File.Copy(legacySettings, DefaultSettingsPath, overwrite: false);
            }
            catch (Exception ex)
            {
                System.Diagnostics.Trace.WriteLine($"JadeBamboo: Legacy settings migration skipped: {ex.Message}");
            }
        }
        var legacyModelsDir = Path.Combine(LegacyAppDataDir, "Models");
        if (Directory.Exists(legacyModelsDir))
        {
            try
            {
                foreach (var file in Directory.GetFiles(legacyModelsDir, "*.bin"))
                {
                    var dest = Path.Combine(ModelsDir, Path.GetFileName(file));
                    if (!File.Exists(dest))
                    {
                        File.Move(file, dest);
                    }
                }
            }
            catch (Exception ex)
            {
                System.Diagnostics.Trace.WriteLine($"JadeBamboo: Legacy model migration skipped: {ex.Message}");
            }
        }
    }

    public static AppSettings LoadFrom(string settingsPath)
    {
        try
        {
            var dir = Path.GetDirectoryName(settingsPath);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);

            if (File.Exists(settingsPath))
            {
                var json = File.ReadAllText(settingsPath, Encoding.UTF8);
                var loaded = JsonSerializer.Deserialize<AppSettings>(json) ?? new AppSettings();
                loaded._settingsPath = settingsPath;
                loaded.NormalizeAfterLoad();
                return loaded;
            }
        }
        catch (Exception ex)
        {
            System.Diagnostics.Trace.WriteLine($"JadeBamboo: Failed to load {settingsPath}: {ex.Message}");
            try
            {
                if (File.Exists(settingsPath))
                {
                    var backupPath = settingsPath + ".corrupt.bak";
                    File.Copy(settingsPath, backupPath, overwrite: true);
                }
            }
            catch { }
            var fallback = new AppSettings { _settingsPath = settingsPath, WasCorruptReset = true };
            return fallback;
        }
        return new AppSettings { _settingsPath = settingsPath };
    }

    private void NormalizeAfterLoad()
    {
        HistoryLimit = Math.Clamp(HistoryLimit, 50, 500);
        CustomVocabulary ??= "";
        LanguageCode = string.IsNullOrWhiteSpace(LanguageCode) ? "auto" : LanguageCode;
        AsrBaseUrl ??= "https://dashscope.aliyuncs.com/compatible-mode/v1";
        AsrModel ??= "qwen3-asr-flash";
        LlmBaseUrl ??= "https://api.deepseek.com/v1";
        LlmModel ??= "deepseek-flash";
        EncryptedAsrApiKey ??= "";
        EncryptedLlmApiKey ??= "";
        EncryptedHistory ??= "";

        _historyCache.Clear();
        bool migratedLegacyHistory = false;

        if (!string.IsNullOrWhiteSpace(EncryptedHistory) &&
            TryUnprotectSecret(EncryptedHistory, out var histJson) &&
            !string.IsNullOrWhiteSpace(histJson))
        {
            try
            {
                var decoded = JsonSerializer.Deserialize<List<DictationRecord>>(histJson);
                if (decoded != null)
                {
                    _historyCache.AddRange(decoded.Take(HistoryLimit));
                }
            }
            catch (Exception ex)
            {
                System.Diagnostics.Trace.WriteLine($"JadeBamboo: Failed to parse encrypted history: {ex.Message}");
            }
        }
        else if (History is { Count: > 0 })
        {
            _historyCache.AddRange(History.Take(HistoryLimit));
            migratedLegacyHistory = true;
        }

        // Clear plaintext History reference in memory; persist encrypted copy if migrated
        History = null;
        if (migratedLegacyHistory)
        {
            try { SaveLocked(); } catch { }
        }
    }

    public static string ProtectSecret(string plain, out bool succeeded)
    {
        var trimmed = (plain ?? "").Trim();
        if (string.IsNullOrEmpty(trimmed))
        {
            succeeded = true;
            return "";
        }
        try
        {
            var bytes = Encoding.UTF8.GetBytes(trimmed);
            var protectedBytes = ProtectedData.Protect(bytes, null, DataProtectionScope.CurrentUser);
            succeeded = true;
            return Convert.ToBase64String(protectedBytes);
        }
        catch (Exception ex)
        {
            System.Diagnostics.Trace.WriteLine($"JadeBamboo: DPAPI ProtectSecret failed: {ex.Message}");
            succeeded = false;
            return "";
        }
    }

    public static bool TryUnprotectSecret(string? cipherBase64, out string plain)
    {
        if (string.IsNullOrEmpty(cipherBase64))
        {
            plain = "";
            return true;
        }
        try
        {
            var bytes = Convert.FromBase64String(cipherBase64);
            var plainBytes = ProtectedData.Unprotect(bytes, null, DataProtectionScope.CurrentUser);
            plain = Encoding.UTF8.GetString(plainBytes);
            return true;
        }
        catch (Exception ex)
        {
            System.Diagnostics.Trace.WriteLine($"JadeBamboo: DPAPI UnprotectSecret failed: {ex.Message}");
            plain = "";
            return false;
        }
    }
}
