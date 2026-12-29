using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading.Channels;
using VoiceInput.Models;

namespace VoiceInput.Services;

public enum HotkeyAction
{
    None,
    Down,
    Up,
    Cancel
}

public readonly record struct HotkeyDecision(HotkeyAction Action, bool SuppressEvent);

/// <summary>
/// Pure, testable push-to-talk keyboard state machine (I4-WIN-P1-01, WIN-P1-18).
/// Prevents AltGr interference on international keyboards and preserves active recording state
/// across unrelated settings saves.
/// </summary>
public sealed class HotkeyStateMachine
{
    public const int VK_LCONTROL = 0xA2;
    public const int VK_RCONTROL = 0xA3;
    public const int VK_RMENU = 0xA5;    // Right Alt / AltGr
    public const int VK_F13 = 0x7C;
    public const int VK_ESCAPE = 0x1B;

    private PushToTalkKey _hotkey;
    private bool _isDown;
    private bool _cancelled;
    private bool _altGrChordActive;
    private long _lastLeftCtrlDownTickMs = -10_000;

    public bool IsDown => _isDown;
    public PushToTalkKey Hotkey => _hotkey;

    public HotkeyStateMachine(PushToTalkKey initialKey = PushToTalkKey.RightCtrl)
    {
        _hotkey = initialKey;
    }

    /// Updates target key without clobbering an active recording when the key did not change (I4-WIN-P1-01).
    public bool SetHotkey(PushToTalkKey key)
    {
        if (_hotkey == key) return false;
        _hotkey = key;
        _isDown = false;
        _cancelled = false;
        _altGrChordActive = false;
        return true;
    }

    public HotkeyDecision Reset()
    {
        bool wasDown = _isDown && !_cancelled;
        _isDown = false;
        _cancelled = false;
        _altGrChordActive = false;
        return wasDown ? new HotkeyDecision(HotkeyAction.Cancel, false) : new HotkeyDecision(HotkeyAction.None, false);
    }

    public int TargetVkCode => _hotkey switch
    {
        PushToTalkKey.RightAlt => VK_RMENU,
        PushToTalkKey.RightCtrl => VK_RCONTROL,
        PushToTalkKey.LeftCtrl => VK_LCONTROL,
        PushToTalkKey.F13 => VK_F13,
        _ => VK_RCONTROL
    };

    /// Only suppress F13 (and RightAlt when NOT part of an AltGr chord, WIN-P1-18).
    private bool ShouldSuppressTargetKey(bool isAltGrLayout)
    {
        if (_hotkey == PushToTalkKey.F13) return true;
        if (_hotkey == PushToTalkKey.RightAlt) return !isAltGrLayout && !_altGrChordActive;
        return false;
    }

    public HotkeyDecision ProcessKey(
        uint vkCode,
        bool isDownMsg,
        bool isUpMsg,
        bool isInjected,
        long timestampMs,
        bool isAltGrLayout = false)
    {
        if (isInjected)
        {
            return new HotkeyDecision(HotkeyAction.None, false);
        }

        // Track Windows AltGr synthesis: Windows sends VK_LCONTROL immediately before VK_RMENU (<=25ms apart)
        if (vkCode == VK_LCONTROL)
        {
            if (isDownMsg)
            {
                _lastLeftCtrlDownTickMs = timestampMs;
            }
            else if (isUpMsg && _altGrChordActive)
            {
                _altGrChordActive = false;
            }
        }

        if (vkCode == (uint)TargetVkCode)
        {
            // Never hijack international AltGr chord (WIN-P1-18)
            if (_hotkey == PushToTalkKey.RightAlt && isDownMsg &&
                (isAltGrLayout || (timestampMs - _lastLeftCtrlDownTickMs) <= 25))
            {
                _altGrChordActive = true;
                return new HotkeyDecision(HotkeyAction.None, false);
            }
            if (_hotkey == PushToTalkKey.RightAlt && isUpMsg && _altGrChordActive)
            {
                _altGrChordActive = false;
                return new HotkeyDecision(HotkeyAction.None, false);
            }

            bool suppress = ShouldSuppressTargetKey(isAltGrLayout);
            if (isDownMsg)
            {
                if (!_isDown)
                {
                    _isDown = true;
                    _cancelled = false;
                    return new HotkeyDecision(HotkeyAction.Down, suppress);
                }
                return new HotkeyDecision(HotkeyAction.None, suppress);
            }
            if (isUpMsg && _isDown)
            {
                _isDown = false;
                bool shouldFireUp = !_cancelled;
                _cancelled = false;
                return new HotkeyDecision(shouldFireUp ? HotkeyAction.Up : HotkeyAction.None, suppress);
            }
            return new HotkeyDecision(HotkeyAction.None, false);
        }

        if (_isDown && isDownMsg && !_cancelled)
        {
            // Pressing Esc or any chord key while holding Push-to-Talk cancels dictation cleanly
            _cancelled = true;
            return new HotkeyDecision(HotkeyAction.Cancel, vkCode == VK_ESCAPE);
        }

        return new HotkeyDecision(HotkeyAction.None, false);
    }
}

/// <summary>
/// Global Win32 WH_KEYBOARD_LL hook with FIFO Channel event delivery (I4-WIN-P1-02),
/// AltGr keyboard safety (WIN-P1-18), and hook health/reinstall support (I2-WIN-P2-05, I6-LIFE-P2-01).
/// </summary>
public sealed class GlobalHotkeyHook : IDisposable
{
    private const int WH_KEYBOARD_LL = 13;
    private const int WM_KEYDOWN = 0x0100;
    private const int WM_KEYUP = 0x0101;
    private const int WM_SYSKEYDOWN = 0x0104;
    private const int WM_SYSKEYUP = 0x0105;
    private const uint LLKHF_INJECTED = 0x10;
    private const int MAPVK_VK_TO_VSC = 0;

    private delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential)]
    private struct KBDLLHOOKSTRUCT
    {
        public uint vkCode;
        public uint scanCode;
        public uint flags;
        public uint time;
        public IntPtr dwExtraInfo;
    }

    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);

    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool UnhookWindowsHookEx(IntPtr hhk);

    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern IntPtr GetModuleHandle(string? lpModuleName);

    [DllImport("user32.dll")]
    private static extern IntPtr GetKeyboardLayout(uint idThread);

    [DllImport("user32.dll")]
    private static extern short VkKeyScanExW(char ch, IntPtr dwhkl);

    public event Action? OnHotkeyDown;
    public event Action? OnHotkeyUp;
    public event Action? OnHotkeyCancel;

    private readonly LowLevelKeyboardProc _proc;
    private readonly HotkeyStateMachine _stateMachine = new();
    private readonly Channel<HotkeyAction> _eventChannel;
    private readonly CancellationTokenSource _cts = new();
    private readonly Task _consumerTask;
    private IntPtr _hookId = IntPtr.Zero;

    public bool IsHookActive => _hookId != IntPtr.Zero;
    public int LastHookError { get; private set; }

    public GlobalHotkeyHook()
    {
        _proc = HookCallback;
        _eventChannel = Channel.CreateUnbounded<HotkeyAction>(new UnboundedChannelOptions
        {
            SingleReader = true,
            SingleWriter = false
        });
        _consumerTask = Task.Run(ConsumeEventsAsync);
    }

    public void SetHotkey(PushToTalkKey key)
    {
        _stateMachine.SetHotkey(key);
    }

    public bool Start()
    {
        if (_hookId != IntPtr.Zero) return true;
        using var curProcess = Process.GetCurrentProcess();
        using var curModule = curProcess.MainModule;
        _hookId = SetWindowsHookEx(WH_KEYBOARD_LL, _proc, GetModuleHandle(curModule?.ModuleName), 0);
        if (_hookId == IntPtr.Zero)
        {
            LastHookError = Marshal.GetLastWin32Error();
            Trace.WriteLine($"JadeBamboo: SetWindowsHookEx(WH_KEYBOARD_LL) failed with Win32 error {LastHookError}.");
            return false;
        }
        LastHookError = 0;
        return true;
    }

    public bool Reinstall()
    {
        Stop();
        ResetState();
        return Start();
    }

    public void ResetState()
    {
        var decision = _stateMachine.Reset();
        if (decision.Action == HotkeyAction.Cancel)
        {
            _eventChannel.Writer.TryWrite(HotkeyAction.Cancel);
        }
    }

    public void Stop()
    {
        if (_hookId != IntPtr.Zero)
        {
            UnhookWindowsHookEx(_hookId);
            _hookId = IntPtr.Zero;
        }
    }

    public void Dispose()
    {
        Stop();
        _eventChannel.Writer.TryComplete();
        _cts.Cancel();
        try { _consumerTask.Wait(TimeSpan.FromMilliseconds(250)); } catch { }
        _cts.Dispose();
    }

    private async Task ConsumeEventsAsync()
    {
        try
        {
            await foreach (var action in _eventChannel.Reader.ReadAllAsync(_cts.Token))
            {
                try
                {
                    switch (action)
                    {
                        case HotkeyAction.Down:
                            OnHotkeyDown?.Invoke();
                            break;
                        case HotkeyAction.Up:
                            OnHotkeyUp?.Invoke();
                            break;
                        case HotkeyAction.Cancel:
                            OnHotkeyCancel?.Invoke();
                            break;
                    }
                }
                catch (Exception ex)
                {
                    Trace.WriteLine($"JadeBamboo: Hotkey handler exception ({action}): {ex.Message}");
                }
            }
        }
        catch (OperationCanceledException) { }
    }

    /// Detects whether the active Windows keyboard layout uses AltGr (Ctrl+Alt shift state = 6) for common symbols like '@' or '€'.
    private static bool CurrentLayoutHasAltGr()
    {
        try
        {
            IntPtr hkl = GetKeyboardLayout(0);
            foreach (char ch in new[] { '@', '€', '\\', '{', '[' })
            {
                short scan = VkKeyScanExW(ch, hkl);
                if (scan != -1)
                {
                    int shiftState = (scan >> 8) & 0xFF;
                    if ((shiftState & 0x06) == 0x06) return true; // Ctrl + Alt = AltGr
                }
            }
        }
        catch { }
        return false;
    }

    private IntPtr HookCallback(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0)
        {
            var kb = Marshal.PtrToStructure<KBDLLHOOKSTRUCT>(lParam);
            int msg = wParam.ToInt32();
            bool isDownMsg = msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN;
            bool isUpMsg = msg == WM_KEYUP || msg == WM_SYSKEYUP;
            bool isInjected = (kb.flags & LLKHF_INJECTED) != 0;
            bool isAltGrLayout = _stateMachine.Hotkey == PushToTalkKey.RightAlt && CurrentLayoutHasAltGr();

            var decision = _stateMachine.ProcessKey(
                kb.vkCode,
                isDownMsg,
                isUpMsg,
                isInjected,
                Environment.TickCount64,
                isAltGrLayout
            );

            if (decision.Action != HotkeyAction.None)
            {
                // Non-blocking FIFO enqueue so WH_KEYBOARD_LL never blocks and events never reorder
                _eventChannel.Writer.TryWrite(decision.Action);
            }
            if (decision.SuppressEvent)
            {
                return (IntPtr)1;
            }
        }
        return CallNextHookEx(_hookId, nCode, wParam, lParam);
    }
}
