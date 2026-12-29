<p align="center">
  <strong>English</strong> |
  <a href="README.zh-CN.md">简体中文</a> |
  <a href="README.ja.md">日本語</a> |
  <a href="README.ko.md">한국어</a> |
  <a href="README.fr.md">Français</a>
</p>

# JadeBamboo · 传音符箓

Local-first, offline-capable multilingual push-to-talk voice input for **macOS 14+** (SwiftUI / AppKit) and **Windows 10/11** (.NET 8 WPF).

🌐 **Website**: [https://voice.shameless.top](https://voice.shameless.top) · 📦 **Releases**: [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) · 🔒 **Privacy**: [PRIVACY.md](PRIVACY.md) · 📖 **Guide (ZH)**: [docs/GUIDE.md](docs/GUIDE.md)

Hold **`Fn`** on macOS or **`Right Ctrl`** on Windows (or any custom key) to speak, watch real-time 5-pillar bamboo waveform feedback in a frameless floating capsule HUD, and release to insert punctuated, unit-normalized text into any focused application.

---

## Core Capabilities

- **On-Device & Multi-Backend ASR**:
  - **Local Qwen3-ASR (Apple Silicon MLX, macOS)** — one-click local runtime & 4-bit weights (`mlx-community/Qwen3-ASR-0.6B-4bit`) running in a token-authenticated localhost daemon with automatic 5-minute idle sleep.
  - **3 Curated Local Offline Whisper Q5 Models (`whisper.cpp`)** — SHA-256 verified one-click downloads from **ModelScope**, **HF-Mirror**, or **Hugging Face**:
    | Model | Size | Best For |
    |---|---|---|
    | `Whisper Large v3 Turbo (Q5)` | ~547 MB | Recommended default — fast & accurate across ZH / EN / JA / KO / FR |
    | `Whisper Small (Q5)` | ~190 MB | Lightweight / low-RAM machines |
    | `Whisper Large v3 (Q5)` | ~1.08 GB | Maximum multilingual accuracy & heavy accents |
  - **LAN GPU Node** — connect to a private RFC1918 OpenAI-compatible server on your local network (Bonjour discovery on macOS; manual IP on Windows).
  - **Cloud ASR (Optional BYOK)** — Alibaba DashScope (`qwen3-asr-flash`), SiliconFlow (`SenseVoiceSmall`), Groq (`whisper-large-v3-turbo`), OpenAI (`gpt-4o-transcribe`), or custom HTTPS endpoints.
  - **Multi-Clause Auto-Detect**: Splits natural speech pauses and decodes clauses cleanly across Chinese, English, Japanese, Korean & French (plus `zh-TW` on macOS).
- **Audio DSP & On-Device Voiceprint**:
  - 16 kHz PCM capture with DC offset removal, 80 Hz high-pass rumble filter, peak-safe RMS Automatic Gain Control (AGC), and 120s bounded capture buffer with 110s warning.
  - **18-D On-Device Speaker Voiceprint Filter (macOS, opt-in)**: Learns your voice after 3 dictations and filters out interrupting background speakers locally.
- **Trigger, Editing & Delivery**:
  - **Custom Hotkeys**, **Double-Tap Hands-Free Lock** (macOS), and **`Esc` Instant Cancel**.
  - **Tab Voice Command Mode (macOS)**: Highlight text in any app, hold your hotkey, tap `Tab`, and speak an instruction (e.g., *"Translate to English"*, *"Make this more concise"*) to rewrite in place without Auto-Enter.
  - **Deterministic Engineering Unit Normalization & Smart Punctuation**: Converts spoken units (`100 MHz`, `2 GB`, `10–20 ms`, `99.5%`) while strictly protecting `5G`/`5G-A`, URLs, paths, and CLI commands; automatically skipped in Terminals & IDEs.
  - **Optional Conservative AI Refinement & Target-Language Translation**: OpenAI-compatible `/chat/completions` (DeepSeek, OpenAI, Gemini, DashScope, Ollama) with XML `<transcript>` prompt-injection delimiters, 3 runtime conservation invariants (URLs/paths, Arabic numerals, negation polarity), and a 0ms LRU cache.
  - **Smart Per-App Safety**: Auto-Press Enter is **off by default**; when enabled, Smart Per-App Profiles automatically suppress Auto-Enter in Terminals, IDEs, and Document editors while keeping instant send in chat apps.
  - **Transcript Inbox (`50–500` items) & Clipboard History (`40` items)**: Dual-track Raw vs. Polished history, focus-loss Draft Pad salvage, and strict password-box / credential-manager blocking.

---

## macOS vs. Windows Feature Parity

| Capability | macOS 14+ (Apple Silicon) | Windows 10 / 11 (x64) |
|---|---|---|
| Local Offline Whisper (`whisper-server` / `whisper-cli` + SHA-256) | ✅ (3 curated Q5 models) | ✅ (`Large v3 Turbo Q5`) |
| Local Qwen3-ASR (Apple MLX Daemon) | ✅ | — (use Cloud DashScope or LAN Node) |
| Cloud ASR (DashScope / SiliconFlow / Groq / OpenAI / LAN) | ✅ | ✅ |
| 16 kHz DC + 80 Hz HPF + AGC Audio DSP | ✅ (`vDSP`) | ✅ |
| 5-Language Smart Punctuation & Unit Normalizer | ✅ | ✅ |
| Conservative AI Refinement (XML Guard + Conservation Invariants + LRU) | ✅ | ✅ |
| Password Box & Credential Manager Hard-Block | ✅ (Secure Input + AX) | ✅ (UIA `IsPassword` + Process Guard) |
| Smart Per-App Auto-Enter Safety (Terminals / IDEs / Docs) | ✅ | ✅ (incl. UWP `ApplicationFrameHost`) |
| Concurrent Multi-App Dictation & Floating Draft Pad | ✅ | Single-flight with Cancel |
| Tab Voice Command Mode & Target-Language Translation | ✅ | Planned (V2) |
| Double-Tap Hands-Free Lock & 18-D Local Voiceprint & 15 Accents | ✅ | Planned (V2) |
| 5-Language App UI (`EN / ZH / JA / KO / FR`) | ✅ | English UI |
| Launch at Login & GitHub Releases Update Checker | ✅ (`SMAppService`) | ✅ (HKCU Run) |

---

## Quick Install

### macOS (Apple Silicon, One-Line Terminal Install)

```bash
curl -fsSL https://raw.githubusercontent.com/acshameless/JadeBamboo/main/install.sh | bash
```

Or download directly from [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) (`JadeBamboo-macOS.dmg` or `JadeBamboo-Windows-x64.zip`) and verify against `SHA256SUMS.txt`:

```bash
# macOS
shasum -a 256 -c SHA256SUMS.txt

# Windows (PowerShell)
Get-FileHash -Algorithm SHA256 JadeBamboo-Windows-x64.zip
```

> **Code signing transparency**: Community builds are currently **ad-hoc signed** on macOS (not Apple-notarized) and **unsigned** on Windows (Windows Defender SmartScreen may warn on first run). Always verify `SHA256SUMS.txt` before opening:
> - **macOS**: Right-click `/Applications/JadeBamboo.app` → **Open**, or allow under **System Settings → Privacy & Security**.
> - **Windows**: Click **More info → Run anyway** after verifying the SHA-256 checksum.

> **Cost note (BYOK)**: JadeBamboo itself is 100% free and open source (MIT). On-device Whisper, Qwen3-ASR MLX, and Apple Speech cost **\$0**. Optional Cloud ASR or AI Refinement APIs use your own API key and are billed directly by your chosen provider.

---

## Troubleshooting & Uninstall

- **macOS hotkey stopped working after upgrading**: Because community builds are ad-hoc signed, macOS TCC ties Accessibility approval to the previous binary signature. Open **System Settings → Privacy & Security → Accessibility**, remove (`-`) and re-add `JadeBamboo`, or run:
  ```bash
  tccutil reset Accessibility com.voiceinput.app
  ```
- **External keyboard without `Fn` key**: Open **Preferences → General & Trigger** and pick **`Right ⌥`** or record any custom key (such as `F5` or `Right ⌃`).
- **Windows international keyboard (AltGr)**: JadeBamboo defaults to **`Right Ctrl`** so European AltGr characters (`@`, `€`, `\`) are never intercepted.
- **Uninstall**:
  - **macOS**: `bash uninstall.sh` (keeps local models/settings) or `bash uninstall.sh --purge` (erases app, preferences, history, models, Keychain keys, and resets Accessibility TCC).
  - **Windows**: Quit from the system tray, delete `JadeBamboo.exe`, and optionally remove `%LOCALAPPDATA%\JadeBamboo` (or click **Erase All Local Data** in Preferences).

---

## Build from Source

### macOS 14+ (Swift 5.9+)

```bash
make build      # Compile & ad-hoc sign build/JadeBamboo.app
make run        # Build and launch
make install    # Atomically install to /Applications/JadeBamboo.app
make test       # Run XCTest suite (swift test)
make uninstall  # Run uninstall.sh
make clean      # Remove build artifacts
```

### Windows 10/11 (.NET 8 SDK)

```powershell
pwsh -File windows/build.ps1
```

---

## Privacy & Resource Footprint

See [PRIVACY.md](PRIVACY.md) for the complete data-flow boundary matrix and [.github/SECURITY.md](.github/SECURITY.md) for vulnerability reporting.

- **Zero Telemetry**: No analytics, no crash uploads, no accounts. Local files on macOS use `0600` permissions excluded from Time Machine; Windows history and keys use Windows DPAPI under non-roaming `%LOCALAPPDATA%\JadeBamboo`.
- **Featherweight Footprint**: Idles at **~35 MB RAM / 0% CPU**. Local Whisper / Qwen3 daemons automatically sleep after 5 minutes idle.
- **Minimum Requirements**:
  - Cloud / Apple Speech: macOS 14+ or Windows 10/11, 2-core CPU, 50 MB disk.
  - Local Offline Whisper: Apple Silicon (M1+) or 4-core x64 CPU, 8 GB RAM, 1.1 GB free disk.
  - Local Qwen3-ASR (MLX): Apple Silicon (M1+), 8 GB+ Unified Memory, 1.5 GB free disk.

## License & Notices

MIT License — see [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Contributions welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
