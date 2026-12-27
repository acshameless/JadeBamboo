using System.Diagnostics;
using System.Runtime.InteropServices;

namespace VoiceInput.Services;

/// <summary>
/// Windows per-application context guard matching macOS AppProfileRuleEngine:
/// suppresses accidental Auto-Enter in Terminals, IDEs, and Docs while allowing Chat & general apps.
/// </summary>
public static class AppProfileGuard
{
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    private static readonly HashSet<string> TerminalAndIdeProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "windowsterminal", "wt", "powershell", "pwsh", "cmd", "conhost", "alacritty", "wezterm-gui",
        "code", "cursor", "windsurf", "devenv", "rider64", "idea64", "pycharm64", "webstorm64"
    };

    private static readonly HashSet<string> DocAndMailProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "winword", "notion", "obsidian", "outlook", "olk", "thunderbird", "typora", "notepad", "notepad++"
    };

    public static bool IsTerminalOrIde(IntPtr hWnd) => Matches(hWnd, TerminalAndIdeProcesses);
    public static bool IsDocOrMail(IntPtr hWnd) => Matches(hWnd, DocAndMailProcesses);

    public static bool ShouldAutoPressEnter(bool globalAutoEnter, IntPtr targetHwnd)
    {
        if (!globalAutoEnter) return false;
        if (IsTerminalOrIde(targetHwnd) || IsDocOrMail(targetHwnd)) return false;
        return true;
    }

    private static bool Matches(IntPtr hWnd, HashSet<string> set)
    {
        if (hWnd == IntPtr.Zero) return false;
        try
        {
            GetWindowThreadProcessId(hWnd, out uint pid);
            using var proc = Process.GetProcessById((int)pid);
            return set.Contains(proc.ProcessName);
        }
        catch
        {
            return false;
        }
    }
}
