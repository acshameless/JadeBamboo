using System.Runtime.InteropServices;
using System.Windows;

namespace VoiceInput.Services;

/// <summary>
/// Focus-bound clipboard + SendInput Ctrl+V injector with original clipboard restoration.
/// </summary>
public sealed class TextInjector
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

    public static bool IsOwnProcessWindow(IntPtr hWnd)
    {
        if (hWnd == IntPtr.Zero) return false;
        GetWindowThreadProcessId(hWnd, out uint pid);
        return pid == (uint)Environment.ProcessId;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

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
        "1password", "bitwarden", "keepassxc", "keepass", "lastpass", "dashlane", "enpass"
    };

    public static bool IsCredentialManagerWindow(IntPtr hWnd)
    {
        if (hWnd == IntPtr.Zero) return false;
        try
        {
            GetWindowThreadProcessId(hWnd, out uint pid);
            using var proc = System.Diagnostics.Process.GetProcessById((int)pid);
            return BlockedCredentialProcesses.Contains(proc.ProcessName);
        }
        catch
        {
            return false;
        }
    }

    public async Task<bool> InjectAsync(string text, IntPtr expectedTargetWindow, bool pressEnterAfterPaste = false)
    {
        if (string.IsNullOrWhiteSpace(text)) return false;
        if (expectedTargetWindow == IntPtr.Zero || IsOwnProcessWindow(expectedTargetWindow) ||
            IsCredentialManagerWindow(expectedTargetWindow) || GetForegroundWindow() != expectedTargetWindow)
            return false;

        string? previousClipboardText = null;
        bool hadPreviousText = false;
        await System.Windows.Application.Current.Dispatcher.InvokeAsync(() =>
        {
            try
            {
                if (System.Windows.Clipboard.ContainsText())
                {
                    previousClipboardText = System.Windows.Clipboard.GetText();
                    hadPreviousText = true;
                }
            }
            catch { }
            // Tag clipboard data so Windows 10/11 Win+V Clipboard History ignores transient dictation pastes
            var dataObj = new System.Windows.DataObject();
            dataObj.SetData(System.Windows.DataFormats.UnicodeText, text);
            dataObj.SetData("ExcludeClipboardContentFromMonitorProcessing", 0);
            System.Windows.Clipboard.SetDataObject(dataObj, false);
        });

        await Task.Delay(25);
        if (GetForegroundWindow() != expectedTargetWindow)
        {
            await RestoreClipboardIfUnchangedAsync(text, previousClipboardText, hadPreviousText);
            return false;
        }

        if (!SendCtrlV())
        {
            await RestoreClipboardIfUnchangedAsync(text, previousClipboardText, hadPreviousText);
            return false;
        }

        if (pressEnterAfterPaste)
        {
            await Task.Delay(95);
            if (GetForegroundWindow() == expectedTargetWindow)
            {
                _ = SendEnter();
            }
            await Task.Delay(355);
        }
        else
        {
            await Task.Delay(450);
        }

        await RestoreClipboardIfUnchangedAsync(text, previousClipboardText, hadPreviousText);
        return true;
    }

    private static async Task RestoreClipboardIfUnchangedAsync(string injectedText, string? previousText, bool hadPreviousText)
    {
        if (!hadPreviousText || previousText == null) return;
        await System.Windows.Application.Current.Dispatcher.InvokeAsync(() =>
        {
            try
            {
                if (System.Windows.Clipboard.ContainsText() && System.Windows.Clipboard.GetText() == injectedText)
                {
                    System.Windows.Clipboard.SetText(previousText);
                }
            }
            catch { }
        });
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
}
