using System.Diagnostics;
using System.Drawing;
using System.Media;
using System.Windows;
using System.Windows.Forms;
using VoiceInput.Models;
using VoiceInput.Services;
using VoiceInput.UI;

namespace VoiceInput;

public partial class App : System.Windows.Application
{
    private readonly AppSettings _settings = AppSettings.Shared;
    private readonly GlobalHotkeyHook _hotkeyHook = new();
    private readonly AudioCaptureService _audio = new();
    private readonly ASRService _asr = new();
    private readonly LLMRefiner _llm = new();
    private readonly TextInjector _injector = new();

    private FloatingHudWindow _hud = null!;
    private SettingsWindow? _settingsWindow;
    private NotifyIcon _trayIcon = null!;

    private readonly object _recordingLock = new();
    private IntPtr _boundWindow;
    private bool _isRecording;
    private Mutex? _singleInstanceMutex;
    private bool _ownsSingleInstanceMutex;

    protected override void OnStartup(StartupEventArgs e)
    {
        // Single-instance guard with AbandonedMutexException recovery (avoids JD3-008 crash-relaunch brick)
        _singleInstanceMutex = new Mutex(false, @"Local\JadeBambooSingleInstance");
        try
        {
            _ownsSingleInstanceMutex = _singleInstanceMutex.WaitOne(0, false);
        }
        catch (AbandonedMutexException)
        {
            _ownsSingleInstanceMutex = true;
        }
        if (!_ownsSingleInstanceMutex)
        {
            _singleInstanceMutex.Dispose();
            _singleInstanceMutex = null;
            Shutdown(0);
            return;
        }

        base.OnStartup(e);
        _hud = new FloatingHudWindow();

        _audio.OnAudioLevel += level => _hud.UpdateAudioLevel(level);
        _hotkeyHook.SetHotkey(_settings.Hotkey);
        _hotkeyHook.OnHotkeyDown += HandleHotkeyDown;
        _hotkeyHook.OnHotkeyUp += HandleHotkeyUp;
        _hotkeyHook.OnHotkeyCancel += HandleHotkeyCancel;
        _hotkeyHook.Start();

        _settings.SettingsChanged += () => _hotkeyHook.SetHotkey(_settings.Hotkey);

        SetupTrayIcon();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _hotkeyHook.Dispose();
        _audio.Dispose();
        _asr.Dispose();
        _trayIcon?.Dispose();
        if (_ownsSingleInstanceMutex && _singleInstanceMutex != null)
        {
            try { _singleInstanceMutex.ReleaseMutex(); } catch { }
        }
        _singleInstanceMutex?.Dispose();
        base.OnExit(e);
    }

    private void SetupTrayIcon()
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add("Settings…", null, (_, _) => OpenSettings());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit JadeBamboo", null, (_, _) => Shutdown());

        _trayIcon = new NotifyIcon
        {
            Text = "JadeBamboo — Hold Push-to-Talk to Dictate",
            Icon = SystemIcons.Information,
            ContextMenuStrip = menu,
            Visible = true
        };
        _trayIcon.DoubleClick += (_, _) => OpenSettings();
    }

    private void OpenSettings()
    {
        Dispatcher.Invoke(() =>
        {
            if (_settingsWindow == null || !_settingsWindow.IsLoaded)
            {
                _settingsWindow = new SettingsWindow(_settings, _asr, _llm);
            }
            _settingsWindow.RefreshHistory();
            _settingsWindow.Show();
            _settingsWindow.Activate();
        });
    }

    private void HandleHotkeyDown()
    {
        lock (_recordingLock)
        {
            if (_isRecording) return;
            _boundWindow = TextInjector.GetForegroundWindow();
            if (_boundWindow == IntPtr.Zero) return;
            _isRecording = true;
        }

        try
        {
            _hud.ShowRecording("Listening…");
            _audio.Start();
        }
        catch (Exception ex)
        {
            lock (_recordingLock) { _isRecording = false; }
            _hud.ShowTemporaryStatus($"Mic error: {ex.Message}", false);
        }
    }

    private void HandleHotkeyCancel()
    {
        lock (_recordingLock)
        {
            if (!_isRecording) return;
            _isRecording = false;
        }
        _audio.Cancel();
        _hud.HideHud();
    }

    private void HandleHotkeyUp()
    {
        IntPtr targetHwnd;
        lock (_recordingLock)
        {
            if (!_isRecording) return;
            _isRecording = false;
            targetHwnd = _boundWindow;
        }
        // Atomically detach audio samples synchronously BEFORE Task.Run so rapid re-presses never race
        var rawSamples = _audio.StopAndCaptureRaw();
        var sw = Stopwatch.StartNew();

        _ = Task.Run(async () =>
        {
            var trimmedSamples = AudioCaptureService.TrimSilence(rawSamples);
            if (trimmedSamples.Length < AudioCaptureService.TargetSampleRate / 8)
            {
                _hud.HideHud();
                return;
            }

            _hud.ShowProcessing("Transcribing…");
            var wav = AudioCaptureService.EncodeWav(trimmedSamples);

            string transcript;
            try
            {
                transcript = await _asr.TranscribeAsync(wav, _settings);
            }
            catch (Exception ex)
            {
                _hud.ShowTemporaryStatus(ex.Message, false);
                return;
            }

            if (string.IsNullOrWhiteSpace(transcript))
            {
                _hud.HideHud();
                return;
            }

            var finalText = transcript;
            bool llmSucceeded = false;
            if (_settings.LlmEnabled && !string.IsNullOrWhiteSpace(_settings.GetLlmApiKey()))
            {
                _hud.ShowProcessing("Refining…");
                try
                {
                    finalText = await _llm.RefineAsync(transcript, _settings);
                    llmSucceeded = true;
                }
                catch { finalText = transcript; }
            }

            finalText = UnitNormalizer.Normalize(finalText);
            if (!llmSucceeded && !AppProfileGuard.IsTerminalOrIde(targetHwnd))
            {
                finalText = SmartPunctuator.Punctuate(finalText);
            }
            bool isOwnWindow = TextInjector.IsOwnProcessWindow(targetHwnd);
            bool shouldAutoEnter = AppProfileGuard.ShouldAutoPressEnter(_settings.AutoPressEnter, targetHwnd);

            bool injected = !isOwnWindow && await _injector.InjectAsync(finalText, targetHwnd, pressEnterAfterPaste: shouldAutoEnter);
            sw.Stop();
            _settings.AddHistory(finalText, _settings.Engine.ToString(), _settings.LanguageCode, (int)sw.ElapsedMilliseconds);
            if (injected)
            {
                if (_settings.SoundFeedbackEnabled) SystemSounds.Asterisk.Play();
                var toast = shouldAutoEnter
                    ? "✓ 已插入并回车 · 原剪贴板已保留"
                    : "✓ 已插入 · 原剪贴板已保留";
                _hud.ShowTemporaryStatus(toast, true);
            }
            else
            {
                // Own app window or focus changed: copy to clipboard ONLY (do nothing else)
                await Dispatcher.InvokeAsync(() =>
                {
                    try { System.Windows.Clipboard.SetText(finalText); } catch { }
                    _trayIcon.ShowBalloonTip(
                        3500,
                        "传音符箓 · 已自动复制",
                        $"已复制到剪贴板，按 Ctrl+V 即可粘贴：\n{finalText[..Math.Min(finalText.Length, 80)]}",
                        ToolTipIcon.Info
                    );
                });
                _hud.ShowTemporaryStatus("✓ 已复制到剪贴板 (Ctrl+V)", true);
            }
        });
    }
}
