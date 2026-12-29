# Privacy Policy & Data Flow Boundary — JadeBamboo

JadeBamboo (**传音符箓**) is built as a **local-first, zero-telemetry** desktop voice input application for macOS and Windows. We do not operate any backend servers, analytics, telemetry pipelines, crash uploaders, or user accounts.

## 1. Where Your Data Goes (Exact Network Boundary)

| Feature | Default State | Leaves Your Device? | Destination |
|---|---|---|---|
| **Local Offline Whisper (`whisper.cpp`)** | Optional (1-click download) | **No** (inference 100% on-device) | Model weights downloaded once from user-chosen mirror (ModelScope / HF-Mirror / Hugging Face) with SHA-256 verification. |
| **Local Qwen3-ASR (Apple Silicon MLX)** | Optional (1-click install) | **No** (inference 100% on-device via localhost daemon with per-launch bearer token) | Runtime packages (`uv` + `mlx-audio`) & Hugging Face weights downloaded once during setup. |
| **Apple Speech (macOS Built-in)** | macOS fallback default | Prefers on-device (`requiresOnDeviceRecognition = true` when supported) | May fall back to Apple Speech servers if the chosen locale lacks on-device Apple Speech packs. |
| **LAN ASR Node** | Off (blank URL by default) | Local RFC1918 LAN only | User-selected private IPv4/loopback host discovered via Bonjour or entered manually. |
| **Cloud ASR API** (DashScope / Groq / SiliconFlow / OpenAI / Custom) | Off (requires user API key) | **Yes** — audio WAV sent directly to your configured provider | Your configured HTTPS endpoint (BYOK). Subject to that provider's privacy policy. |
| **Conservative AI Refinement & Tab Voice Command Mode** | Off (requires user API key) | **Yes** — transcript text (and highlighted selection in Tab Command Mode) sent directly to your configured LLM endpoint | Your configured HTTPS endpoint (BYOK). Custom vocabulary & accent hints are **NOT** sent unless you explicitly enable **"Share voice profile with AI"** (off by default). |
| **Update Checker** | Manual trigger only | **Metadata-only GET** to GitHub Releases | `api.github.com/repos/acshameless/JadeBamboo/releases/latest` (or redirect on `github.com`); no version fingerprint or device ID sent. |
| **Telemetry / Crash Uploads** | None | **Never** | MetricKit diagnostics on macOS stay strictly local in `~/Library/Application Support/VoiceInput/`. |

## 2. Local Storage & Encryption at Rest

- **API Keys**: Stored strictly in **macOS Keychain** (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, service `com.voiceinput.app`) or **Windows DPAPI** (`DataProtectionScope.CurrentUser`). Never written to plaintext JSON or logs.
- **Transcript History, Clipboard History & Personal Voice Profile**:
  - **macOS**: Stored under `~/Library/Application Support/VoiceInput/` with owner-only `0600` file permissions (`0700` directory) and `isExcludedFromBackup = true` (excluded from Time Machine / iCloud Drive).
  - **Windows**: Stored under `%LOCALAPPDATA%\JadeBamboo\settings.json` (non-roaming) with dictation history encrypted at rest via Windows DPAPI.
- **Incognito & Erasure**: You can disable local history saving at any time (**Save Dictation History** toggle) or permanently erase all keys, preferences, history, and voiceprints via **Erase All Local Data** (or `bash uninstall.sh --purge` on macOS).

## 3. Password & Sensitive Input Protection

- Dictation and Tab Voice Command Mode are **blocked** whenever macOS Secure Input (`IsSecureEventInputEnabled()`), Windows UI Automation password fields (`IsPassword == true`), or known password managers (`1Password`, `Bitwarden`, `KeePassXC`, `KeePass`, `LastPass`, `Dashlane`, `Enpass`, `Proton Pass`, `Apple Passwords`, `Keychain Access`, `CredentialUIBroker`, `consent.exe`) are active.
- Transient dictation pastes include `org.nspasteboard.TransientType` / `org.nspasteboard.ConcealedType` (macOS) and `ExcludeClipboardContentFromMonitorProcessing` (Windows) so third-party clipboard managers skip them.

## 4. Logging & Temporary Audio Files

- Temporary WAV clips created for CLI fallback are deleted immediately in `finally`/`defer` blocks and swept on startup.
- Application logs (`os.Logger` / `Trace`) never print API keys, raw audio samples, or full user transcripts.
