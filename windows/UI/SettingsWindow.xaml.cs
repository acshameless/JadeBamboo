using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using VoiceInput.Models;
using VoiceInput.Services;
using Brush = System.Windows.Media.Brush;
using Button = System.Windows.Controls.Button;
using Color = System.Windows.Media.Color;
using ComboBox = System.Windows.Controls.ComboBox;

namespace VoiceInput.UI;

public partial class SettingsWindow : Window
{
    private readonly AppSettings _settings;
    private readonly ASRService _asrService;
    private readonly LLMRefiner _llmRefiner;
    private readonly UpdateChecker _updateChecker;

    private CancellationTokenSource? _downloadCts;
    private bool _isLoading;
    private bool _asrKeyDecryptFailed;
    private bool _llmKeyDecryptFailed;
    private List<DictationRecord> _displayedHistory = new();

    private static readonly Brush SuccessInk = CreateFrozen(22, 107, 64);  // #166B40 (>= 5.7:1 on #F5F0E4, I6-A11Y-P2-05)
    private static readonly Brush ErrorInk = CreateFrozen(180, 35, 24);    // #B42318
    private static readonly Brush NeutralInk = CreateFrozen(86, 77, 66);   // #564D42

    private static SolidColorBrush CreateFrozen(byte r, byte g, byte b)
    {
        var bsh = new SolidColorBrush(Color.FromRgb(r, g, b));
        bsh.Freeze();
        return bsh;
    }

    public SettingsWindow(
        AppSettings settings,
        ASRService asrService,
        LLMRefiner llmRefiner,
        UpdateChecker? updateChecker = null)
    {
        InitializeComponent();
        _settings = settings;
        _asrService = asrService;
        _llmRefiner = llmRefiner;
        _updateChecker = updateChecker ?? new UpdateChecker();
        LoadValues();
    }

    public void RefreshHistory()
    {
        var query = (HistorySearchBox?.Text ?? "").Trim();
        var snapshot = _settings.GetHistorySnapshot(); // Thread-safe snapshot (I2-WIN-P2-02)
        _displayedHistory = string.IsNullOrEmpty(query)
            ? snapshot.ToList()
            : snapshot.Where(r =>
                r.Text.Contains(query, StringComparison.OrdinalIgnoreCase) ||
                (r.RawText != null && r.RawText.Contains(query, StringComparison.OrdinalIgnoreCase))).ToList();

        HistoryList.Items.Clear();
        foreach (var rec in _displayedHistory)
        {
            string rawTag = rec.HasDistinctRawText ? " [AI]" : "";
            HistoryList.Items.Add($"[{rec.Timestamp:yyyy-MM-dd HH:mm} · {rec.EngineLabel} · {rec.LatencyMs}ms{rawTag}]  {rec.Text}");
        }
    }

    private void LoadValues()
    {
        _isLoading = true; // Prevents SelectionChanged from calling _settings.Save() during init (I5-IMPL-P2-04, WIN-P3-10)
        try
        {
            VersionText.Text = $"v{UpdateChecker.CurrentVersion}";
            SelectComboByTag(LanguageCombo, _settings.LanguageCode);
            SelectComboByTag(MirrorCombo, _settings.DownloadSource.ToString());
            SelectComboByTag(HotkeyCombo, _settings.Hotkey == PushToTalkKey.LeftCtrl ? "RightCtrl" : _settings.Hotkey.ToString());

            // Populate microphone devices (WIN-P3-01)
            MicCombo.Items.Clear();
            var devices = AudioCaptureService.GetInputDevices();
            ComboBoxItem? selectedMic = null;
            foreach (var dev in devices)
            {
                var item = new ComboBoxItem { Tag = dev.DeviceNumber, Content = dev.Name };
                MicCombo.Items.Add(item);
                if (dev.DeviceNumber == _settings.MicrophoneDeviceNumber) selectedMic = item;
            }
            MicCombo.SelectedItem = selectedMic ?? (MicCombo.Items.Count > 0 ? MicCombo.Items[0] : null);

            // Preserve DPAPI ciphertext if transient decryption fails (I2-WIN-P3-02)
            _asrKeyDecryptFailed = !_settings.TryGetAsrApiKey(out var asrKey);
            if (_settings.AsrBaseUrl.Contains("dashscope", StringComparison.OrdinalIgnoreCase))
            {
                QwenKeyBox.Password = asrKey;
            }
            else
            {
                FastCloudUrlBox.Text = _settings.AsrBaseUrl;
                FastCloudModelBox.Text = _settings.AsrModel;
                FastCloudKeyBox.Password = asrKey;
            }

            _llmKeyDecryptFailed = !_settings.TryGetLlmApiKey(out var llmKey);
            LlmEnabledCheck.IsChecked = _settings.LlmEnabled;
            SendVocabCheck.IsChecked = _settings.SendVoiceProfileToLlm;
            LlmUrlBox.Text = _settings.LlmBaseUrl;
            LlmModelBox.Text = _settings.LlmModel;
            LlmKeyBox.Password = llmKey;

            VocabularyBox.Text = _settings.CustomVocabulary;
            LaunchAtLoginCheck.IsChecked = AppSettings.IsLaunchAtLoginEnabled();
            AutoEnterCheck.IsChecked = _settings.AutoPressEnter;
            SmartProfilesCheck.IsChecked = _settings.SmartProfilesEnabled;
            SmartPunctCheck.IsChecked = _settings.SmartPunctuationEnabled;
            SaveHistoryCheck.IsChecked = _settings.SaveDictationHistory;
            SoundCheck.IsChecked = _settings.SoundFeedbackEnabled;
            UpdateSidebarStatus();

            if (_asrKeyDecryptFailed)
            {
                SetBanner(AsrStatusBanner, "Existing ASR API key could not be decrypted; leave blank to keep stored key or re-enter.", BannerKind.Error);
            }
            if (_llmKeyDecryptFailed)
            {
                SetBanner(LlmStatusBanner, "Existing AI API key could not be decrypted; leave blank to keep stored key or re-enter.", BannerKind.Error);
            }

            RefreshLocalStatus();
            RefreshHistory();
        }
        finally
        {
            _isLoading = false;
        }
    }

    private void UpdateSidebarStatus()
    {
        SidebarStatusText.Text = $"Hold {_settings.Hotkey} • {_settings.Engine}";
    }

    private void RefreshLocalStatus()
    {
        bool installed = ASRService.IsLocalModelInstalled();
        bool hasRuntime = ASRService.FindWhisperServer() != null || ASRService.FindWhisperCli() != null;
        LocalModelStatusText.Text = installed
            ? (hasRuntime ? "✓ Ready (547 MB + local Whisper runtime)" : "Model downloaded (place whisper-server.exe or whisper-cli.exe next to app)")
            : "Not downloaded (547 MB)";
        DownloadLocalBtn.Content = installed ? "Re-download" : "Download (547 MB)";
    }

    private void SwitchTab(UIElement activePanel, Button activeNav)
    {
        SpeechPanel.Visibility = Visibility.Collapsed;
        LlmPanel.Visibility = Visibility.Collapsed;
        HistoryPanel.Visibility = Visibility.Collapsed;
        GeneralPanel.Visibility = Visibility.Collapsed;
        activePanel.Visibility = Visibility.Visible;

        var emerald = CreateFrozen(13, 53, 46);
        var gold = CreateFrozen(231, 201, 131);
        var ivory = CreateFrozen(248, 243, 232);

        foreach (var btn in new[] { NavSpeechBtn, NavLlmBtn, NavHistoryBtn, NavGeneralBtn })
        {
            btn.Background = btn == activeNav ? gold : System.Windows.Media.Brushes.Transparent;
            btn.Foreground = btn == activeNav ? emerald : ivory;
            btn.FontWeight = btn == activeNav ? FontWeights.SemiBold : FontWeights.Normal;
        }
    }

    private void NavSpeech_Click(object sender, RoutedEventArgs e) => SwitchTab(SpeechPanel, NavSpeechBtn);
    private void NavLlm_Click(object sender, RoutedEventArgs e) => SwitchTab(LlmPanel, NavLlmBtn);
    private void NavHistory_Click(object sender, RoutedEventArgs e) { RefreshHistory(); SwitchTab(HistoryPanel, NavHistoryBtn); }
    private void NavGeneral_Click(object sender, RoutedEventArgs e) => SwitchTab(GeneralPanel, NavGeneralBtn);

    private void LanguageCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isLoading) return;
        if (LanguageCombo.SelectedItem is ComboBoxItem item && item.Tag is string code)
        {
            _settings.LanguageCode = code;
            _settings.Save();
        }
    }

    private void FastCloudPreset_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isLoading || FastCloudUrlBox == null || FastCloudModelBox == null) return;
        if (FastCloudPresetCombo.SelectedItem is ComboBoxItem item && item.Tag is string tag)
        {
            switch (tag)
            {
                case "siliconflow":
                    FastCloudUrlBox.Text = "https://api.siliconflow.cn/v1";
                    FastCloudModelBox.Text = "FunAudioLLM/SenseVoiceSmall";
                    break;
                case "groq":
                    FastCloudUrlBox.Text = "https://api.groq.com/openai/v1";
                    FastCloudModelBox.Text = "whisper-large-v3-turbo";
                    break;
                case "openai":
                    FastCloudUrlBox.Text = "https://api.openai.com/v1";
                    FastCloudModelBox.Text = "gpt-4o-transcribe";
                    break;
            }
        }
    }

    private async void TestQwen_Click(object sender, RoutedEventArgs e)
    {
        SetBanner(AsrStatusBanner, "Testing Qwen3-ASR connection…", BannerKind.Neutral);
        try
        {
            var res = await _asrService.TestCloudConnectionAsync("https://dashscope.aliyuncs.com/compatible-mode/v1", QwenKeyBox.Password, "qwen3-asr-flash");
            SetBanner(AsrStatusBanner, $"Connected: {res}", BannerKind.Success);
        }
        catch (Exception ex) { SetBanner(AsrStatusBanner, ex.Message, BannerKind.Error); }
    }

    private void SaveQwen_Click(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrWhiteSpace(QwenKeyBox.Password))
        {
            if (_asrKeyDecryptFailed && !string.IsNullOrEmpty(_settings.EncryptedAsrApiKey))
            {
                SetBanner(AsrStatusBanner, "Stored key kept; re-enter API key to overwrite.", BannerKind.Neutral);
                return;
            }
            SetBanner(AsrStatusBanner, "Please enter your DashScope API Key.", BannerKind.Error);
            return;
        }
        if (!_settings.SetAsrApiKey(QwenKeyBox.Password))
        {
            SetBanner(AsrStatusBanner, "Failed to encrypt API Key with Windows DPAPI.", BannerKind.Error);
            return;
        }
        _asrKeyDecryptFailed = false;
        _settings.Engine = ASREngine.Qwen3Cloud;
        _settings.AsrBaseUrl = "https://dashscope.aliyuncs.com/compatible-mode/v1";
        _settings.AsrModel = "qwen3-asr-flash";
        _settings.Save();
        UpdateSidebarStatus();
        SetBanner(AsrStatusBanner, "Qwen3-ASR is now active.", BannerKind.Success);
    }

    private async void DownloadLocal_Click(object sender, RoutedEventArgs e)
    {
        if (_downloadCts != null)
        {
            _downloadCts.Cancel();
            return;
        }

        var sourceTag = (MirrorCombo.SelectedItem as ComboBoxItem)?.Tag as string ?? "ModelScope";
        var source = Enum.TryParse<ModelDownloadSource>(sourceTag, out var parsed) ? parsed : ModelDownloadSource.ModelScope;
        _settings.DownloadSource = source;
        _settings.Save();

        _downloadCts = new CancellationTokenSource();
        LocalDownloadBar.Visibility = Visibility.Visible;
        DownloadLocalBtn.Content = "Cancel";
        try
        {
            var progress = new Progress<(double p, double rec, double tot)>(val =>
            {
                LocalDownloadBar.Value = val.p * 100.0;
                LocalModelStatusText.Text = $"Downloading… {val.p * 100:0}% ({val.rec:0.0} / {val.tot:0.0} MB)";
            });
            await _asrService.DownloadLocalModelAsync(source, progress, _downloadCts.Token);
            SetBanner(AsrStatusBanner, "Downloaded & SHA-256 verified Whisper Large v3 Turbo Q5.", BannerKind.Success);
        }
        catch (OperationCanceledException)
        {
            SetBanner(AsrStatusBanner, "Download cancelled.", BannerKind.Neutral);
        }
        catch (Exception ex)
        {
            SetBanner(AsrStatusBanner, $"Download failed: {ex.Message}", BannerKind.Error);
        }
        finally
        {
            _downloadCts?.Dispose();
            _downloadCts = null;
            LocalDownloadBar.Visibility = Visibility.Collapsed;
            RefreshLocalStatus();
        }
    }

    private void ActivateLocal_Click(object sender, RoutedEventArgs e)
    {
        if (!ASRService.IsLocalModelInstalled())
        {
            SetBanner(AsrStatusBanner, "Download Whisper Large v3 Turbo first.", BannerKind.Error);
            return;
        }
        _settings.Engine = ASREngine.LocalWhisper;
        _settings.Save();
        UpdateSidebarStatus();
        SetBanner(AsrStatusBanner, "Local Offline Whisper is now active.", BannerKind.Success);
    }

    private async void TestFastCloud_Click(object sender, RoutedEventArgs e)
    {
        SetBanner(AsrStatusBanner, "Testing Cloud ASR connection…", BannerKind.Neutral);
        try
        {
            var res = await _asrService.TestCloudConnectionAsync(FastCloudUrlBox.Text, FastCloudKeyBox.Password, FastCloudModelBox.Text);
            SetBanner(AsrStatusBanner, $"Connected: {res}", BannerKind.Success);
        }
        catch (Exception ex) { SetBanner(AsrStatusBanner, ex.Message, BannerKind.Error); }
    }

    private void SaveFastCloud_Click(object sender, RoutedEventArgs e)
    {
        var url = FastCloudUrlBox.Text.Trim();
        var model = FastCloudModelBox.Text.Trim();
        try
        {
            // Validate URL before persisting (I6-FILE-P3-01)
            _ = ASRService.ValidateEndpoint(url, "/audio/transcriptions");
        }
        catch (Exception ex)
        {
            SetBanner(AsrStatusBanner, ex.Message, BannerKind.Error);
            return;
        }
        if (string.IsNullOrWhiteSpace(model))
        {
            SetBanner(AsrStatusBanner, "Please enter a model name.", BannerKind.Error);
            return;
        }
        if (string.IsNullOrWhiteSpace(FastCloudKeyBox.Password) && !ASRService.IsPrivateOrLoopbackHost(new Uri(url).Host))
        {
            if (!_asrKeyDecryptFailed)
            {
                SetBanner(AsrStatusBanner, "Please enter an API Key.", BannerKind.Error);
                return;
            }
        }
        else if (!string.IsNullOrWhiteSpace(FastCloudKeyBox.Password))
        {
            if (!_settings.SetAsrApiKey(FastCloudKeyBox.Password))
            {
                SetBanner(AsrStatusBanner, "Failed to encrypt API Key with Windows DPAPI.", BannerKind.Error);
                return;
            }
            _asrKeyDecryptFailed = false;
        }

        _settings.Engine = ASREngine.FastCloud;
        _settings.AsrBaseUrl = url;
        _settings.AsrModel = model;
        _settings.Save();
        UpdateSidebarStatus();
        SetBanner(AsrStatusBanner, $"Cloud / LAN ASR ({_settings.AsrModel}) is now active.", BannerKind.Success);
    }

    private async void TestLlm_Click(object sender, RoutedEventArgs e)
    {
        SetBanner(LlmStatusBanner, "Testing AI Refinement connection…", BannerKind.Neutral);
        try
        {
            var sample = await _llmRefiner.TestConnectionAsync(LlmUrlBox.Text, LlmKeyBox.Password, LlmModelBox.Text);
            SetBanner(LlmStatusBanner, $"Connected! Sample: {sample}", BannerKind.Success);
        }
        catch (Exception ex) { SetBanner(LlmStatusBanner, ex.Message, BannerKind.Error); }
    }

    private void SaveLlm_Click(object sender, RoutedEventArgs e)
    {
        var url = LlmUrlBox.Text.Trim();
        try
        {
            if (!string.IsNullOrEmpty(url))
            {
                _ = ASRService.ValidateEndpoint(url, "/chat/completions");
            }
        }
        catch (Exception ex)
        {
            SetBanner(LlmStatusBanner, ex.Message, BannerKind.Error);
            return;
        }

        // Preserve existing ciphertext if DPAPI decrypt failed and user left box blank (I2-WIN-P3-02)
        if (!string.IsNullOrEmpty(LlmKeyBox.Password) || !_llmKeyDecryptFailed)
        {
            if (!_settings.SetLlmApiKey(LlmKeyBox.Password))
            {
                SetBanner(LlmStatusBanner, "Failed to encrypt API Key with Windows DPAPI.", BannerKind.Error);
                return;
            }
            _llmKeyDecryptFailed = false;
        }

        _settings.LlmEnabled = LlmEnabledCheck.IsChecked == true;
        _settings.SendVoiceProfileToLlm = SendVocabCheck.IsChecked == true;
        _settings.LlmBaseUrl = url;
        _settings.LlmModel = LlmModelBox.Text.Trim();
        _settings.Save();
        _llmRefiner.ClearCache();
        SetBanner(LlmStatusBanner, "AI Refinement settings saved (API key encrypted with Windows DPAPI).", BannerKind.Success);
    }

    private void HistorySearchBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (_isLoading) return;
        RefreshHistory();
    }

    private void ClearHistory_Click(object sender, RoutedEventArgs e)
    {
        var confirm = System.Windows.MessageBox.Show(
            "Permanently clear all saved transcripts?",
            "Clear Transcript Inbox",
            MessageBoxButton.YesNo,
            MessageBoxImage.Warning);
        if (confirm != MessageBoxResult.Yes) return;

        _settings.ClearHistory();
        RefreshHistory();
        SetBanner(HistoryStatusBanner, "Transcript history cleared.", BannerKind.Neutral);
    }

    private void DeleteHistory_Click(object sender, RoutedEventArgs e)
    {
        int idx = HistoryList.SelectedIndex;
        if (idx >= 0 && idx < _displayedHistory.Count)
        {
            _settings.DeleteHistory(_displayedHistory[idx].Id);
            RefreshHistory();
            SetBanner(HistoryStatusBanner, "Entry deleted.", BannerKind.Neutral);
        }
    }

    private void CopyRawHistory_Click(object sender, RoutedEventArgs e)
    {
        int idx = HistoryList.SelectedIndex;
        if (idx >= 0 && idx < _displayedHistory.Count)
        {
            var rec = _displayedHistory[idx];
            CopyToClipboardSafe(rec.RawText ?? rec.Text, "Copied raw transcript to clipboard.");
        }
    }

    private void HistoryList_DoubleClick(object sender, MouseButtonEventArgs e)
    {
        int idx = HistoryList.SelectedIndex;
        if (idx >= 0 && idx < _displayedHistory.Count)
        {
            CopyToClipboardSafe(_displayedHistory[idx].Text, "Copied transcript to clipboard.");
        }
    }

    private void CopyToClipboardSafe(string text, string successMsg)
    {
        try
        {
            System.Windows.Clipboard.SetText(text);
            SetBanner(HistoryStatusBanner, successMsg, BannerKind.Success);
        }
        catch (Exception ex)
        {
            SetBanner(HistoryStatusBanner, $"Clipboard busy: {ex.Message}", BannerKind.Error);
        }
    }

    private void SaveGeneral_Click(object sender, RoutedEventArgs e)
    {
        if (HotkeyCombo.SelectedItem is ComboBoxItem item && item.Tag is string tag && Enum.TryParse<PushToTalkKey>(tag, out var key))
        {
            _settings.Hotkey = key;
        }
        if (MicCombo.SelectedItem is ComboBoxItem micItem && micItem.Tag is int devNum)
        {
            _settings.MicrophoneDeviceNumber = devNum;
        }
        _settings.CustomVocabulary = VocabularyBox.Text;
        _settings.AutoPressEnter = AutoEnterCheck.IsChecked == true;
        _settings.SmartProfilesEnabled = SmartProfilesCheck.IsChecked == true;
        _settings.SmartPunctuationEnabled = SmartPunctCheck.IsChecked == true;
        _settings.SaveDictationHistory = SaveHistoryCheck.IsChecked == true;
        _settings.SoundFeedbackEnabled = SoundCheck.IsChecked == true;
        AppSettings.SetLaunchAtLogin(LaunchAtLoginCheck.IsChecked == true);
        _settings.Save();
        UpdateSidebarStatus();
        SetBanner(GeneralStatusBanner, "Preferences saved.", BannerKind.Success);
    }

    private async void CheckUpdates_Click(object sender, RoutedEventArgs e)
    {
        SetBanner(GeneralStatusBanner, "Checking GitHub Releases…", BannerKind.Neutral);
        var res = await _updateChecker.CheckForUpdatesAsync();
        switch (res.Kind)
        {
            case UpdateCheckKind.UpdateAvailable:
                SetBanner(GeneralStatusBanner, $"Update available: v{res.LatestVersion} (current v{res.CurrentVersion}).", BannerKind.Success);
                var open = System.Windows.MessageBox.Show(
                    $"JadeBamboo v{res.LatestVersion} is available. Open the GitHub Releases page?",
                    "Update Available",
                    MessageBoxButton.YesNo,
                    MessageBoxImage.Information);
                if (open == MessageBoxResult.Yes && UpdateChecker.IsAllowedReleaseUrl(res.ReleaseUrl))
                {
                    try { Process.Start(new ProcessStartInfo(res.ReleaseUrl!) { UseShellExecute = true }); } catch { }
                }
                break;
            case UpdateCheckKind.UpToDate:
                SetBanner(GeneralStatusBanner, $"Up to date (v{res.CurrentVersion}).", BannerKind.Success);
                break;
            case UpdateCheckKind.Failed:
                SetBanner(GeneralStatusBanner, $"Update check failed: {res.Message}", BannerKind.Error);
                break;
        }
    }

    private void EraseAll_Click(object sender, RoutedEventArgs e)
    {
        var confirm = System.Windows.MessageBox.Show(
            "This will permanently erase all saved API keys, custom vocabulary, preferences, and transcript history. Continue?",
            "Erase All Local Data",
            MessageBoxButton.YesNo,
            MessageBoxImage.Warning);
        if (confirm != MessageBoxResult.Yes) return;

        _settings.EraseAllLocalData();
        _llmRefiner.ClearCache();
        LoadValues();
        SetBanner(GeneralStatusBanner, "All local data erased.", BannerKind.Neutral);
    }

    private enum BannerKind { Neutral, Success, Error }

    private static void SetBanner(TextBlock tb, string msg, BannerKind kind)
    {
        tb.Text = msg;
        tb.Foreground = kind switch
        {
            BannerKind.Success => SuccessInk,
            BannerKind.Error => ErrorInk,
            _ => NeutralInk
        };
    }

    private static void SelectComboByTag(ComboBox combo, string tag)
    {
        foreach (ComboBoxItem item in combo.Items)
        {
            if (string.Equals(item.Tag as string, tag, StringComparison.OrdinalIgnoreCase))
            {
                combo.SelectedItem = item;
                return;
            }
        }
        if (combo.Items.Count > 0) combo.SelectedIndex = 0;
    }
}
