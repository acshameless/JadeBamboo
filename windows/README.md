# JadeBamboo for Windows 10 / 11

Native **.NET 8 WPF** edition of **JadeBamboo (传音符箓)** with the Emerald & Gold design language and local-first architecture:

- **Global Push-to-Talk Hotkey (`WH_KEYBOARD_LL`)**: Defaults to **`Right Ctrl`** (international AltGr-safe), plus `Right Alt` and `F13`, delivered via a FIFO `Channel` consumer with power-resume/session-unlock re-hooking and `Esc`/chord cancellation.
- **Frameless Floating Capsule HUD (`WS_EX_NOACTIVATE`)**: Multi-monitor aware (tracks target foreground window), elapsed timer, GPU `ScaleTransform` 5-bar waveform honoring Windows `ClientAreaAnimation`, and UIA live-region announcements.
- **16 kHz Audio DSP + VAD**: `NAudio` PCM capture with microphone selector, 110s/120s cap alerts, VAD silence trimming, and DC + 80 Hz HPF + AGC speech enhancement matching macOS.
- **Offline & Cloud Multilingual ASR**:
  - **Local Offline Whisper (`ggml-large-v3-turbo-q5_0.bin`)**: Built-in SHA-256 verified downloader (ModelScope / HF-Mirror / Hugging Face) with disk-space pre-check, resident `whisper-server.exe` bound to a Win32 Job Object (`KILL_ON_JOB_CLOSE`), and 45s-bounded `whisper-cli.exe` fallback.
  - **Cloud / LAN ASR**: Alibaba DashScope (`qwen3-asr-flash`), SiliconFlow (`SenseVoiceSmall`), Groq, OpenAI, or RFC1918 LAN endpoints (HTTPS required for remote; cloud metadata `169.254.0.0/16` blocked).
- **Conservative AI Refinement & Local Text Processing**: XML `<transcript>` delimiters, 3 conservation invariants, 0ms LRU cache, instant phonetic term fixer, 5-language `SmartPunctuator`, and `UnitNormalizer`.
- **Privacy & Security**: UIA `IsPassword` and fail-closed credential-manager blocking, smart per-app Auto-Enter suppression (including UWP `ApplicationFrameHost`), multi-format clipboard preservation, DPAPI-encrypted secrets & transcript history under non-roaming `%LOCALAPPDATA%\JadeBamboo`, Launch at Login, and SemVer 2.0.0 Update Checker.

## Build & Test Locally on Windows

Requires `.NET 8.0 SDK` (pinned in root `global.json`):

```powershell
pwsh -File windows/build.ps1
```

Or run unit/chaos tests directly:

```powershell
dotnet test windows/Tests/JadeBamboo.Windows.Tests.csproj -c Release
```

Output: `dist-win\JadeBamboo.exe` (single-file self-contained executable with embedded `JadeBamboo.ico`).
