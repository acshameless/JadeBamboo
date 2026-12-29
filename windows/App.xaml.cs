using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Media;
using System.Windows;
using System.Windows.Forms;
using System.Windows.Threading;
using Microsoft.Win32;
using VoiceInput.Models;
using VoiceInput.Services;
using VoiceInput.UI;

namespace VoiceInput;

public partial class App : System.Windows.Application
{
    private const string SingleInstanceMutexName = @"Local\JadeBambooSingleInstance";
    private const string ActivateEventName = @"Local\JadeBambooActivateSettings";

    private readonly AppSettings _settings = AppSettings.Shared;
    private readonly GlobalHotkeyHook _hotkeyHook = new();
    private readonly AudioCaptureService _audio = new();
    private readonly ASRService _asr = new();
    private readonly LLMRefiner _llm = new();
    private readonly TextInjector _injector = new();
    private readonly UpdateChecker _updateChecker = new();

    private FloatingHudWindow _hud = null!;
    private SettingsWindow? _settingsWindow;
    private NotifyIcon _trayIcon = null!;
    private Icon? _customTrayIcon;

    private readonly object _recordingLock = new();
    private IntPtr _boundWindow;
    private bool _isRecording;
    private CancellationTokenSource? _activeSessionCts;

    private Mutex? _singleInstanceMutex;
    private bool _ownsSingleInstanceMutex;
    private EventWaitHandle? _activateEvent;
    private CancellationTokenSource? _activateWatchCts;

    protected override void OnStartup(StartupEventArgs e)
    {
        // Global unhandled exception guards so background/UI exceptions never silently crash (I2-WIN-P1-02)
        DispatcherUnhandledException += OnDispatcherUnhandledException;
        AppDomain.CurrentDomain.UnhandledException += OnDomainUnhandledException;
        TaskScheduler.UnobservedTaskException += OnUnobservedTaskException;

        // Single-instance guard with AbandonedMutexException recovery + activate existing instance (I2-WIN-P3-06)
        _singleInstanceMutex = new Mutex(false, SingleInstanceMutexName);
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
            try
            {
                if (EventWaitHandle.TryOpenExisting(ActivateEventName, out var existingEvt))
                {
                    using (existingEvt) { existingEvt.Set(); }
                }
            }
            catch { }
            _singleInstanceMutex.Dispose();
            _singleInstanceMutex = null;
            Shutdown(0);
            return;
        }

        base.OnStartup(e);
        SweepOrphanedTempFiles();
        StartActivateSignalListener();

        _hud = new FloatingHudWindow();

        _audio.OnAudioLevel += level => _hud.UpdateAudioLevel(level);
        _audio.OnDurationWarning += secs => _hud.ShowTemporaryStatus($"Recording cap in {secs}s", false);
        _audio.OnBufferCapReached += () => _hud.ShowTemporaryStatus("120s limit reached — release to transcribe", false);
        _audio.OnCaptureError += err =>
        {
            lock (_recordingLock) { _isRecording = false; }
            _hud.ShowTemporaryStatus(err, false);
        };

        _hotkeyHook.SetHotkey(_settings.Hotkey);
        _hotkeyHook.OnHotkeyDown += HandleHotkeyDown;
        _hotkeyHook.OnHotkeyUp += HandleHotkeyUp;
        _hotkeyHook.OnHotkeyCancel += HandleHotkeyCancel;
        bool hookOk = _hotkeyHook.Start();

        _settings.SettingsChanged += () => _hotkeyHook.SetHotkey(_settings.Hotkey);
        _settings.HistoryChanged += () => Dispatcher.BeginInvoke(() => _settingsWindow?.RefreshHistory());

        // Power sleep/wake & session lock observers (I6-LIFE-P2-01, I6-LIFE-P2-02)
        SystemEvents.PowerModeChanged += OnPowerModeChanged;
        SystemEvents.SessionSwitch += OnSessionSwitch;

        SetupTrayIcon();

        if (!hookOk)
        {
            _trayIcon.ShowBalloonTip(
                4000,
                "JadeBamboo — Hotkey Hook Inactive",
                $"Global keyboard hook failed (Win32 error {_hotkeyHook.LastHookError}). Try restarting or running with standard privileges.",
                ToolTipIcon.Warning
            );
        }
        else if (_settings.WasCorruptReset)
        {
            _trayIcon.ShowBalloonTip(
                4000,
                "JadeBamboo — Settings Reset",
                "Corrupt settings.json was backed up to settings.json.corrupt.bak and defaults were restored.",
                ToolTipIcon.Warning
            );
        }
    }

    protected override void OnExit(ExitEventArgs e)
    {
        SystemEvents.PowerModeChanged -= OnPowerModeChanged;
        SystemEvents.SessionSwitch -= OnSessionSwitch;
        DispatcherUnhandledException -= OnDispatcherUnhandledException;
        AppDomain.CurrentDomain.UnhandledException -= OnDomainUnhandledException;
        TaskScheduler.UnobservedTaskException -= OnUnobservedTaskException;

        CancelInFlightSession();
        _activateWatchCts?.Cancel();
        _activateWatchCts?.Dispose();
        _activateEvent?.Dispose();

        _hotkeyHook.Dispose();
        _audio.Dispose();
        _asr.Dispose();
        _llm.Dispose(); // WIN-P3-09
        _injector.Dispose();
        _updateChecker.Dispose();
        _trayIcon?.Dispose();
        _customTrayIcon?.Dispose();

        if (_ownsSingleInstanceMutex && _singleInstanceMutex != null)
        {
            try { _singleInstanceMutex.ReleaseMutex(); } catch { }
        }
        _singleInstanceMutex?.Dispose();
        base.OnExit(e);
    }

    private void OnDispatcherUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        Trace.WriteLine($"JadeBamboo UI exception: {e.Exception}");
        e.Handled = true;
        try { _hud?.ShowTemporaryStatus($"Unexpected UI error: {e.Exception.Message}", false); } catch { }
    }

    private static void OnDomainUnhandledException(object sender, UnhandledExceptionEventArgs e)
    {
        Trace.WriteLine($"JadeBamboo fatal domain exception: {e.ExceptionObject}");
    }

    private static void OnUnobservedTaskException(object? sender, UnobservedTaskExceptionEventArgs e)
    {
        Trace.WriteLine($"JadeBamboo unobserved task exception: {e.Exception}");
        e.SetObserved();
    }

    private void OnPowerModeChanged(object sender, PowerModeChangedEventArgs e)
    {
        if (e.Mode == PowerModes.Suspend)
        {
            HandleHotkeyCancel();
            _hotkeyHook.ResetState();
            _llm.ClearCache();
        }
        else if (e.Mode == PowerModes.Resume)
        {
            Dispatcher.BeginInvoke(() => _hotkeyHook.Reinstall());
        }
    }

    private void OnSessionSwitch(object sender, SessionSwitchEventArgs e)
    {
        if (e.Reason == SessionSwitchReason.SessionLock || e.Reason == SessionSwitchReason.ConsoleDisconnect)
        {
            HandleHotkeyCancel();
            _hotkeyHook.ResetState();
            _llm.ClearCache();
        }
        else if (e.Reason == SessionSwitchReason.SessionUnlock || e.Reason == SessionSwitchReason.ConsoleConnect)
        {
            Dispatcher.BeginInvoke(() => _hotkeyHook.Reinstall());
        }
    }

    private void StartActivateSignalListener()
    {
        try
        {
            _activateEvent = new EventWaitHandle(false, EventResetMode.AutoReset, ActivateEventName);
            _activateWatchCts = new CancellationTokenSource();
            var ct = _activateWatchCts.Token;
            var evt = _activateEvent;
            _ = Task.Run(() =>
            {
                var handles = new WaitHandle[] { evt, ct.WaitHandle };
                while (!ct.IsCancellationRequested)
                {
                    int idx = WaitHandle.WaitAny(handles);
                    if (idx == 0)
                    {
                        OpenSettings();
                    }
                    else
                    {
                        break;
                    }
                }
            }, ct);
        }
        catch { }
    }

    private static void SweepOrphanedTempFiles()
    {
        try
        {
            var tempDir = Path.GetTempPath();
            var cutoff = DateTime.UtcNow.AddMinutes(-10);
            foreach (var pattern in new[] { "voiceinput-*.wav", "jadebamboo-*.wav" })
            {
                foreach (var file in Directory.EnumerateFiles(tempDir, pattern))
                {
                    try
                    {
                        if (File.GetLastWriteTimeUtc(file) < cutoff)
                        {
                            File.Delete(file);
                        }
                    }
                    catch { }
                }
            }
        }
        catch { }
    }

    private void SetupTrayIcon()
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add("Settings…", null, (_, _) => OpenSettings());
        menu.Items.Add("Check for Updates…", null, (_, _) => _ = CheckForUpdatesInteractiveAsync());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit JadeBamboo", null, (_, _) => Shutdown());

        Icon trayIcon = SystemIcons.Information;
        try
        {
            var uri = new Uri("pack://application:,,,/Resources/JadeBamboo.ico", UriKind.Absolute);
            var streamInfo = GetResourceStream(uri);
            if (streamInfo != null)
            {
                using var stream = streamInfo.Stream;
                _customTrayIcon = new Icon(stream);
                trayIcon = _customTrayIcon;
            }
        }
        catch { }

        _trayIcon = new NotifyIcon
        {
            Text = "JadeBamboo — Hold Push-to-Talk to Dictate",
            Icon = trayIcon,
            ContextMenuStrip = menu,
            Visible = true
        };
        _trayIcon.DoubleClick += (_, _) => OpenSettings();
    }

    private async Task CheckForUpdatesInteractiveAsync()
    {
        var result = await _updateChecker.CheckForUpdatesAsync();
        await Dispatcher.InvokeAsync(() =>
        {
            switch (result.Kind)
            {
                case UpdateCheckKind.UpdateAvailable:
                    var choice = System.Windows.MessageBox.Show(
                        $"JadeBamboo v{result.LatestVersion} is available (current: v{result.CurrentVersion}).\n\nOpen the GitHub release page now?",
                        "JadeBamboo Update Available",
                        MessageBoxButton.YesNo,
                        MessageBoxImage.Information);
                    if (choice == MessageBoxResult.Yes && UpdateChecker.IsAllowedReleaseUrl(result.ReleaseUrl))
                    {
                        try { Process.Start(new ProcessStartInfo(result.ReleaseUrl!) { UseShellExecute = true }); } catch { }
                    }
                    break;
                case UpdateCheckKind.UpToDate:
                    System.Windows.MessageBox.Show(
                        $"You are on the latest version (v{result.CurrentVersion}).",
                        "JadeBamboo is Up to Date",
                        MessageBoxButton.OK,
                        MessageBoxImage.Information);
                    break;
                case UpdateCheckKind.Failed:
                    System.Windows.MessageBox.Show(
                        $"Update check failed: {result.Message}",
                        "JadeBamboo Update Check",
                        MessageBoxButton.OK,
                        MessageBoxImage.Warning);
                    break;
            }
        });
    }

    private void OpenSettings()
    {
        Dispatcher.Invoke(() =>
        {
            if (_settingsWindow == null || !_settingsWindow.IsLoaded)
            {
                _settingsWindow = new SettingsWindow(_settings, _asr, _llm, _updateChecker);
            }
            _settingsWindow.RefreshHistory();
            if (_settingsWindow.WindowState == WindowState.Minimized)
            {
                _settingsWindow.WindowState = WindowState.Normal;
            }
            _settingsWindow.Show();
            _settingsWindow.Activate();
        });
    }

    private void CancelInFlightSession()
    {
        CancellationTokenSource? cts;
        lock (_recordingLock)
        {
            cts = _activeSessionCts;
            _activeSessionCts = null;
        }
        try { cts?.Cancel(); } catch { }
        try { cts?.Dispose(); } catch { }
    }

    private void HandleHotkeyDown()
    {
        IntPtr targetHwnd;
        lock (_recordingLock)
        {
            if (_isRecording) return;
            targetHwnd = TextInjector.GetForegroundWindow();
            if (targetHwnd == IntPtr.Zero) return;

            // P0 Privacy Guard: refuse recording in password boxes or credential managers (I2-WIN-P1-04, I5-PROD-P1-01)
            if (TextInjector.IsSecureOrBlockedContext(targetHwnd))
            {
                _hud.ShowTemporaryStatus("Password field protected — dictation blocked", false, targetHwnd);
                return;
            }

            _boundWindow = targetHwnd;
            _isRecording = true;
        }

        try
        {
            _hud.ShowRecording("Listening…", targetHwnd);
            _audio.Start(_settings.MicrophoneDeviceNumber);
        }
        catch (Exception ex)
        {
            lock (_recordingLock) { _isRecording = false; }
            _hud.ShowTemporaryStatus($"Mic error: {ex.Message}", false, targetHwnd);
        }
    }

    private void HandleHotkeyCancel()
    {
        bool wasRecording;
        lock (_recordingLock)
        {
            wasRecording = _isRecording;
            _isRecording = false;
        }
        CancelInFlightSession();
        _audio.Cancel();
        if (wasRecording)
        {
            _hud.ShowTemporaryStatus("Cancelled", false);
        }
        else
        {
            _hud.HideHud();
        }
    }

    private void HandleHotkeyUp()
    {
        IntPtr targetHwnd;
        CancellationTokenSource sessionCts;
        lock (_recordingLock)
        {
            if (!_isRecording) return;
            _isRecording = false;
            targetHwnd = _boundWindow;
            try { _activeSessionCts?.Cancel(); _activeSessionCts?.Dispose(); } catch { }
            sessionCts = new CancellationTokenSource();
            _activeSessionCts = sessionCts;
        }
        var ct = sessionCts.Token;

        // Atomically detach audio samples synchronously BEFORE Task.Run so rapid re-presses never race
        var rawSamples = _audio.StopAndCaptureRaw();
        var sw = Stopwatch.StartNew();

        _ = Task.Run(async () =>
        {
            try
            {
                var trimmedSamples = AudioCaptureService.TrimSilence(rawSamples);
                if (trimmedSamples.Length < AudioCaptureService.TargetSampleRate / 8)
                {
                    _hud.HideHud();
                    return;
                }

                ct.ThrowIfCancellationRequested();
                // DC removal + 80Hz HPF + RMS AGC parity with macOS (I3-PAR-P1-01)
                var enhancedSamples = AudioCaptureService.EnhanceSpeechForASR(trimmedSamples);

                _hud.ShowProcessing("Transcribing…", targetHwnd);
                var wav = AudioCaptureService.EncodeWav(enhancedSamples);

                string transcript;
                try
                {
                    transcript = await _asr.TranscribeAsync(wav, _settings, ct);
                }
                catch (OperationCanceledException)
                {
                    _hud.HideHud();
                    return;
                }
                catch (Exception ex)
                {
                    _hud.ShowTemporaryStatus(ex.Message, false, targetHwnd);
                    return;
                }

                if (string.IsNullOrWhiteSpace(transcript))
                {
                    _hud.HideHud();
                    return;
                }

                ct.ThrowIfCancellationRequested();
                var rawTranscript = transcript;
                var finalText = LLMRefiner.ApplyInstantTermCorrections(transcript);
                bool llmSucceeded = false;
                string? llmFallbackReason = null;

                if (_settings.LlmEnabled && !string.IsNullOrWhiteSpace(_settings.GetLlmApiKey()))
                {
                    _hud.ShowProcessing("Refining…", targetHwnd);
                    try
                    {
                        finalText = await _llm.RefineAsync(finalText, _settings, ct);
                        llmSucceeded = true;
                    }
                    catch (OperationCanceledException)
                    {
                        _hud.HideHud();
                        return;
                    }
                    catch (Exception ex)
                    {
                        Trace.WriteLine($"JadeBamboo LLM refinement fallback: {ex.Message}");
                        llmFallbackReason = ex is LlmRefinerException lre ? lre.ErrorCode : "LLM_ERR";
                    }
                }

                bool isTerminalOrIde = AppProfileGuard.IsTerminalOrIde(targetHwnd);
                if (!isTerminalOrIde)
                {
                    finalText = UnitNormalizer.Normalize(finalText);
                    if (!llmSucceeded && _settings.SmartPunctuationEnabled)
                    {
                        finalText = SmartPunctuator.Punctuate(finalText);
                    }
                }

                ct.ThrowIfCancellationRequested();
                bool isOwnWindow = TextInjector.IsOwnProcessWindow(targetHwnd);
                bool shouldAutoEnter = AppProfileGuard.ShouldAutoPressEnter(
                    _settings.AutoPressEnter,
                    _settings.SmartProfilesEnabled,
                    targetHwnd);

                var injection = isOwnWindow
                    ? new TextInjectionResult(false, true)
                    : await _injector.InjectDetailedAsync(finalText, targetHwnd, pressEnterAfterPaste: shouldAutoEnter, ct: ct);

                sw.Stop();
                _settings.AddHistory(finalText, _settings.Engine.ToString(), _settings.LanguageCode, (int)sw.ElapsedMilliseconds, rawTranscript);

                if (injection.Injected)
                {
                    if (_settings.SoundFeedbackEnabled) SystemSounds.Asterisk.Play();
                    string suffix = injection.ClipboardPreserved ? " · Clipboard preserved" : "";
                    string llmTag = llmFallbackReason != null ? $" (AI fallback: {llmFallbackReason})" : "";
                    var toast = shouldAutoEnter
                        ? $"✓ Inserted & Sent{suffix}{llmTag}"
                        : $"✓ Inserted{suffix}{llmTag}";
                    _hud.ShowTemporaryStatus(toast, true, targetHwnd);
                }
                else
                {
                    // Own app window, password block, or focus changed: copy safely to clipboard ONLY
                    bool copied = false;
                    await Dispatcher.InvokeAsync(() =>
                    {
                        try
                        {
                            System.Windows.Clipboard.SetText(finalText);
                            copied = true;
                        }
                        catch { }

                        if (copied)
                        {
                            _trayIcon.ShowBalloonTip(
                                3500,
                                "JadeBamboo · Copied to Clipboard",
                                $"Press Ctrl+V to paste:\n{finalText[..Math.Min(finalText.Length, 80)]}",
                                ToolTipIcon.Info
                            );
                        }
                    });
                    _hud.ShowTemporaryStatus(
                        copied ? "✓ Copied to Clipboard (Ctrl+V)" : "Saved to History (clipboard busy)",
                        copied,
                        targetHwnd);
                }
            }
            catch (OperationCanceledException)
            {
                _hud.HideHud();
            }
            catch (Exception ex)
            {
                Trace.WriteLine($"JadeBamboo pipeline error: {ex}");
                _hud.ShowTemporaryStatus($"Error: {ex.Message}", false, targetHwnd);
            }
        });
    }
}
