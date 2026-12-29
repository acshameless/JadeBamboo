using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;

namespace VoiceInput.Services;

public readonly record struct TextInjectionResult(bool Injected, bool ClipboardPreserved);

/// <summary>
/// Focus-bound, serialized clipboard + SendInput Ctrl+V injector with UIA password-box guard (I2-WIN-P1-04),
/// fail-closed credential-manager protection (I2-WIN-P2-01), SemaphoreSlim mutual exclusion (WIN-P1-19),
/// and multi-format clipboard snapshot/restoration (WIN-P1-20, I6-FILE-P2-02).
/// </summary>
public sealed class TextInjector : IDisposable
{
    private const uint INPUT_KEYBOARD = 1;
    private const uint KEYEVENTF_KEYUP = 0x0002;
    private const ushort VK_CONTROL = 0x11;
    private const ushort VK_V = 0x56;
    private const ushort VK_RETURN = 0x0D;

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    private readonly SemaphoreSlim _injectGate = new(1, 1);

    public static bool IsOwnProcessWindow(IntPtr hWnd)
    {
        if (hWnd == IntPtr.Zero) return false;
        GetWindowThreadProcessId(hWnd, out uint pid);
        return pid == (uint)Environment.ProcessId;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct INPUT
    {
        public uint type;
        public InputUnion U;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct InputUnion
    {
        [FieldOffset(0)] public MOUSEINPUT mi;
        [FieldOffset(0)] public KEYBDINPUT ki;
        [FieldOffset(0)] public HARDWAREINPUT hi;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MOUSEINPUT
    {
        public int dx;
        public int dy;
        public uint mouseData;
        public uint dwFlags;
        public uint time;
        public IntPtr dwExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct KEYBDINPUT
    {
        public ushort wVk;
        public ushort wScan;
        public uint dwFlags;
        public uint time;
        public IntPtr dwExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct HARDWAREINPUT
    {
        public uint uMsg;
        public ushort wParamL;
        public ushort wParamH;
    }

    /// Exposed for unit/E2E verification: must equal 40 bytes on x64 and 28 bytes on x86.
    public static int InputStructSize => Marshal.SizeOf<INPUT>();

    private static readonly HashSet<string> BlockedCredentialProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "1password", "bitwarden", "keepassxc", "keepass", "lastpass", "dashlane", "enpass",
        "protonpass", "roboform", "nordpass", "credentialuibroker", "consent"
    };

    public static bool IsBlockedCredentialProcessName(string? name) =>
        !string.IsNullOrWhiteSpace(name) && BlockedCredentialProcesses.Contains(name.Trim());

    /// Fail-closed credential-manager check (I2-WIN-P2-01): elevated/inaccessible processes are blocked conservatively.
    public static bool IsCredentialManagerWindow(IntPtr hWnd)
    {
        if (hWnd == IntPtr.Zero) return false;
        if (!AppProfileGuard.TryResolveProcessName(hWnd, out var procName))
        {
            // Fail-closed: cannot inspect elevated window (e.g., UAC/CredentialUIBroker/elevated vault)
            return true;
        }
        return IsBlockedCredentialProcessName(procName);
    }

    /// Checks Windows UI Automation FocusedElement.Current.IsPassword (I2-WIN-P1-04, I5-PROD-P1-01).
    public static bool IsPasswordControlFocused()
    {
        try
        {
            var focused = AutomationElement.FocusedElement;
            if (focused != null && focused.Current.IsPassword)
            {
                return true;
            }
        }
        catch
        {
            // UIA may throw ElementNotAvailableException on transient windows; do not hard-block normal apps here
        }
        return false;
    }

    public static bool IsSecureOrBlockedContext(IntPtr hWnd) =>
        IsCredentialManagerWindow(hWnd) || IsPasswordControlFocused();

    public async Task<TextInjectionResult> InjectDetailedAsync(
        string text,
        IntPtr expectedTargetWindow,
        bool pressEnterAfterPaste = false,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(text)) return new TextInjectionResult(false, true);
        if (expectedTargetWindow == IntPtr.Zero || IsOwnProcessWindow(expectedTargetWindow) ||
            IsSecureOrBlockedContext(expectedTargetWindow) || GetForegroundWindow() != expectedTargetWindow)
        {
            return new TextInjectionResult(false, true);
        }

        await _injectGate.WaitAsync(ct);
        try
        {
            if (ct.IsCancellationRequested || GetForegroundWindow() != expectedTargetWindow ||
                IsSecureOrBlockedContext(expectedTargetWindow))
            {
                return new TextInjectionResult(false, true);
            }

            Dictionary<string, object>? backup = null;
            bool clipboardWriteOk = false;

            await System.Windows.Application.Current.Dispatcher.InvokeAsync(() =>
            {
                backup = SnapshotClipboardSafe();
                try
                {
                    // Tag clipboard data so Windows 10/11 Win+V Clipboard History ignores transient dictation pastes
                    var dataObj = new System.Windows.DataObject();
                    dataObj.SetData(System.Windows.DataFormats.UnicodeText, text);
                    dataObj.SetData("ExcludeClipboardContentFromMonitorProcessing", 0);
                    System.Windows.Clipboard.SetDataObject(dataObj, false);
                    clipboardWriteOk = true;
                }
                catch
                {
                    clipboardWriteOk = false;
                }
            });

            if (!clipboardWriteOk)
            {
                return new TextInjectionResult(false, true);
            }

            await Task.Delay(25, ct);
            if (GetForegroundWindow() != expectedTargetWindow || IsSecureOrBlockedContext(expectedTargetWindow))
            {
                bool restored = await RestoreClipboardIfUnchangedAsync(text, backup);
                return new TextInjectionResult(false, restored);
            }

            if (!SendCtrlV())
            {
                bool restored = await RestoreClipboardIfUnchangedAsync(text, backup);
                return new TextInjectionResult(false, restored);
            }

            if (pressEnterAfterPaste)
            {
                await Task.Delay(95, ct);
                if (GetForegroundWindow() == expectedTargetWindow)
                {
                    _ = SendEnter();
                }
                await Task.Delay(355, ct);
            }
            else
            {
                await Task.Delay(450, ct);
            }

            bool preserved = await RestoreClipboardIfUnchangedAsync(text, backup);
            return new TextInjectionResult(true, preserved);
        }
        finally
        {
            _injectGate.Release();
        }
    }

    public async Task<bool> InjectAsync(string text, IntPtr expectedTargetWindow, bool pressEnterAfterPaste = false)
    {
        var res = await InjectDetailedAsync(text, expectedTargetWindow, pressEnterAfterPaste);
        return res.Injected;
    }

    private static readonly string[] PreservedClipboardFormats =
    {
        System.Windows.DataFormats.UnicodeText,
        System.Windows.DataFormats.Html,
        System.Windows.DataFormats.Rtf,
        System.Windows.DataFormats.FileDrop,
        System.Windows.DataFormats.Bitmap
    };

    private static Dictionary<string, object>? SnapshotClipboardSafe()
    {
        try
        {
            var dataObj = System.Windows.Clipboard.GetDataObject();
            if (dataObj == null) return null;
            var snapshot = new Dictionary<string, object>();
            foreach (var fmt in PreservedClipboardFormats)
            {
                try
                {
                    if (dataObj.GetDataPresent(fmt))
                    {
                        var val = dataObj.GetData(fmt);
                        if (val != null) snapshot[fmt] = val;
                    }
                }
                catch { }
            }
            return snapshot.Count > 0 ? snapshot : null;
        }
        catch
        {
            return null;
        }
    }

    private static async Task<bool> RestoreClipboardIfUnchangedAsync(string injectedText, Dictionary<string, object>? backup)
    {
        if (backup == null || backup.Count == 0) return true;
        bool restored = false;
        await System.Windows.Application.Current.Dispatcher.InvokeAsync(() =>
        {
            try
            {
                if (System.Windows.Clipboard.ContainsText() && System.Windows.Clipboard.GetText() == injectedText)
                {
                    var restoredObj = new System.Windows.DataObject();
                    foreach (var kv in backup)
                    {
                        restoredObj.SetData(kv.Key, kv.Value);
                    }
                    System.Windows.Clipboard.SetDataObject(restoredObj, true);
                    restored = true;
                }
            }
            catch
            {
                restored = false;
            }
        });
        return restored;
    }

    private static bool SendEnter()
    {
        var inputs = new INPUT[]
        {
            MakeKey(VK_RETURN, 0),
            MakeKey(VK_RETURN, KEYEVENTF_KEYUP)
        };
        return SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<INPUT>()) == inputs.Length;
    }

    private static bool SendCtrlV()
    {
        var inputs = new INPUT[]
        {
            MakeKey(VK_CONTROL, 0),
            MakeKey(VK_V, 0),
            MakeKey(VK_V, KEYEVENTF_KEYUP),
            MakeKey(VK_CONTROL, KEYEVENTF_KEYUP)
        };
        return SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<INPUT>()) == inputs.Length;
    }

    private static INPUT MakeKey(ushort vk, uint flags) => new()
    {
        type = INPUT_KEYBOARD,
        U = new InputUnion { ki = new KEYBDINPUT { wVk = vk, dwFlags = flags } }
    };

    public void Dispose() => _injectGate.Dispose();
}
