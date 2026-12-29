using System.Diagnostics;
using System.Runtime.InteropServices;

namespace VoiceInput.Services;

/// <summary>
/// Windows per-application context guard matching macOS AppProfileRuleEngine:
/// suppresses accidental Auto-Enter in Terminals, IDEs, Docs, and unqueryable elevated processes (fail-closed, I2-WIN-P2-01),
/// with UWP ApplicationFrameHost child-window resolution.
/// </summary>
public static class AppProfileGuard
{
    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool EnumChildWindows(IntPtr hWndParent, EnumWindowsProc lpEnumFunc, IntPtr lParam);

    private static readonly HashSet<string> TerminalAndIdeProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "windowsterminal", "wt", "powershell", "pwsh", "cmd", "conhost",
        "alacritty", "wezterm-gui", "wezterm", "hyper", "mintty", "bash", "git-bash", "wsl", "tabby",
        "code", "code - insiders", "vscodium", "cursor", "windsurf", "zed",
        "devenv", "rider64", "idea64", "pycharm64", "webstorm64", "clion64", "goland64", "datagrip64", "studio64",
        "sublime_text"
    };

    private static readonly HashSet<string> DocAndMailProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "winword", "excel", "powerpnt", "onenote", "outlook", "olk", "hxmail", "thunderbird",
        "notion", "obsidian", "logseq", "evernote", "typora", "notepad", "notepad++", "wordpad",
        "wps", "et", "wpp"
    };

    public static bool IsProcessNameTerminalOrIde(string? processName) =>
        !string.IsNullOrWhiteSpace(processName) && TerminalAndIdeProcesses.Contains(processName.Trim());

    public static bool IsProcessNameDocOrMail(string? processName) =>
        !string.IsNullOrWhiteSpace(processName) && DocAndMailProcesses.Contains(processName.Trim());

    public static bool IsTerminalOrIde(IntPtr hWnd) =>
        TryResolveProcessName(hWnd, out var name) && IsProcessNameTerminalOrIde(name);

    public static bool IsDocOrMail(IntPtr hWnd) =>
        TryResolveProcessName(hWnd, out var name) && IsProcessNameDocOrMail(name);

    /// Backward-compatible overload defaulting smartProfilesEnabled = true.
    public static bool ShouldAutoPressEnter(bool globalAutoEnter, IntPtr targetHwnd) =>
        ShouldAutoPressEnter(globalAutoEnter, smartProfilesEnabled: true, targetHwnd);

    public static bool ShouldAutoPressEnter(bool globalAutoEnter, bool smartProfilesEnabled, IntPtr targetHwnd)
    {
        if (!globalAutoEnter) return false;
        if (!smartProfilesEnabled) return true;
        if (targetHwnd == IntPtr.Zero) return false;

        // Fail-closed: if the target process is elevated/unqueryable (e.g., admin PowerShell/Terminal), suppress Auto-Enter (I2-WIN-P2-01).
        if (!TryResolveProcessName(targetHwnd, out var procName))
        {
            return false;
        }
        if (IsProcessNameTerminalOrIde(procName) || IsProcessNameDocOrMail(procName))
        {
            return false;
        }
        return true;
    }

    public static bool TryResolveProcessName(IntPtr hWnd, out string processName)
    {
        processName = "";
        if (hWnd == IntPtr.Zero) return false;
        try
        {
            GetWindowThreadProcessId(hWnd, out uint pid);
            if (pid == 0) return false;
            using var proc = Process.GetProcessById((int)pid);
            var name = proc.ProcessName;

            // Resolve UWP child window host when top-level frame is ApplicationFrameHost
            if (name.Equals("ApplicationFrameHost", StringComparison.OrdinalIgnoreCase))
            {
                string? childName = null;
                EnumChildWindows(hWnd, (child, _) =>
                {
                    GetWindowThreadProcessId(child, out uint childPid);
                    if (childPid != 0 && childPid != pid)
                    {
                        try
                        {
                            using var cProc = Process.GetProcessById((int)childPid);
                            childName = cProc.ProcessName;
                            return false;
                        }
                        catch { }
                    }
                    return true;
                }, IntPtr.Zero);
                if (!string.IsNullOrWhiteSpace(childName))
                {
                    processName = childName;
                    return true;
                }
            }

            processName = name;
            return true;
        }
        catch
        {
            return false;
        }
    }
}
