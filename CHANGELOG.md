# Changelog

All notable changes to **JadeBamboo (传音符箓)** will be documented in this file.

## Unreleased

### Security & Privacy
- **Voice Command Mode Password Guard (`SEC-P0-1`)**: Re-verified secure/password input context immediately before `Tab` Voice Command Mode selection reading, synthetic `Cmd+C`, and final paste (`validateFocus`).
- **Windows UIA Password Guard & Fail-Closed App/Credential Rules**: Added Windows UI Automation `IsPassword` checks before recording and before pasting, fail-closed credential-manager and elevated-process guards, and UWP `ApplicationFrameHost` child-window resolution.
- **Local Qwen3-ASR Daemon Authentication & Isolation**: Added per-launch 32-byte `VOICEINPUT_DAEMON_TOKEN` (`X-VoiceInput-Token` + `hmac.compare_digest`), `ThreadingHTTPServer` + `_INFER_LOCK`, disjoint port pools (`18100-18199` Whisper, `18200-18299` Qwen3), staged atomic venv swap, and orphan pidfile reaping.
- **At-Rest Data Protection**: Moved macOS Dictation History, Clipboard History, and Personal Voice Profile from `UserDefaults` to `~/Library/Application Support/VoiceInput/` with `0600`/`0700` permissions, Time Machine exclusion (`isExcludedFromBackup`), and `.corrupt.bak` quarantine. Moved Windows storage to non-roaming `%LOCALAPPDATA%\JadeBamboo` with DPAPI-encrypted history and automatic migration.
- **SSRF & Transport Hardening**: Blocked link-local and cloud metadata hosts (`169.254.0.0/16`, `fe80::/10`, `metadata.google.internal`) across both HTTP and HTTPS endpoints on macOS and Windows, tightened ATS (`NSAllowsLocalNetworking = true`), and removed bare CWD `whisper-cli.exe` lookup on Windows.
- **LLM Prompt-Injection & Conservation Defense**: Wrapped transcripts in XML `<transcript>` delimiters with escaping, added 3 runtime conservation invariants (literal URLs/paths, Arabic numerals, negation polarity), model-family parameter adaptation (`o1`/`o3`/`o4`/`gpt-5` `max_completion_tokens`, DashScope `qwen3` `enable_thinking: false`), HTTP 429/5xx `Retry-After` retry, and `[[NO_CHANGE]]` command-mode sentinel.

### Fixed & Improved (macOS)
- **Audio & ASR Reliability**: Fixed `CompositeSpeechRecognizer` swallowed errors during `stopRecording`, bounded `FastPCMAudioRecorder` stopped buffers & `AVAudioEngineConfigurationChange` audio-queue teardown, 110s/120s duration cap alerts, iterative shortest-pause merging in `splitByPauses`, restored Whisper temperature fallback (`temperature_inc=0.2`) + repetition-loop collapse, and cached vDSP FFT setup + cepstral mean-centering in `SpeakerVoiceprintFilter`.
- **Session, Hotkey & Paste Safety**: Fixed `FnKeyStateMachine` side-specific modifiers & `Cmd+F5` `keyUp` passthrough, guarded `TextInjector` CJK IME restore against overwriting manual user switches, preserved text to History + Draft Pad on all paste failures, salvaged partial transcripts on recording errors, and added sleep/screen-lock cancellation + single-instance `flock` guard.
- **UI, Accessibility & Localization**: Completed 100% 5-language (`en`, `zh-Hans`, `ja`, `ko`, `fr`) string parity including all 15 accent profiles and 5 `.lproj/InfoPlist.strings`; added `Launch at Login` (`SMAppService`), `Save Dictation History`, `Show Draft Pad After Paste`, sidebar search, confirmation dialogs, Diagnostics export, VoiceOver labels, Reduce Motion / Reduce Transparency compliance, resizable non-floating Settings window with unsaved-edit confirmation, and editable Draft Pad.
- **Text Processing Parity**: Upgraded `SmartPunctuator` to 4-way script handling (ZH/JA/KO/EN+FR) with multi-connector comma loops and embedded-clause guards; fixed `UnitNormalizer` Chinese `零` (`一百零五`), bare `百` (`百分之百`), and `A方案配8G内存`.

### Fixed & Improved (Windows)
- **Hotkey, Audio & Clipboard**: Extracted pure `HotkeyStateMachine` with AltGr keyboard safety, FIFO `Channel<HotkeyAction>` delivery, `RightCtrl` safe default, and power/session-switch hook reinstallation; ported `EnhanceSpeechForASR` (DC + 80Hz HPF + AGC), mic device selector, multi-format clipboard snapshot/restore with `SemaphoreSlim` serialization, Win32 Job Object orphan kill for `whisper-server.exe`, and 45s `whisper-cli.exe` timeout.
- **Settings, Tray & Updates**: Added multi-resolution `JadeBamboo.ico`, `UpdateChecker` (SemVer 2.0.0), Launch at Login, multi-monitor HUD placement with elapsed timer & `ClientAreaAnimation` support, UIA `AutomationProperties`, high-contrast status banners, thread-safe history snapshots, and expanded xUnit regression suite.

### Website, Installer & CI
- **Website (`site/`)**: Removed 9 dead assets and generated WebP versions (~86% payload reduction), added `manifest.json`, `robots.txt`, `sitemap.xml`, `_headers` (CSP/HSTS), Open Graph / JSON-LD metadata, skip-to-content & `:focus-visible`, WAI-ARIA tablist & live announcer, GPU `transform` animations paused offscreen, and accurate 5-language copy.
- **Installer & CI**: Hardened `install.sh` (POSIX `sh` safe, zero-API-quota redirect tag resolution, anchored URL check, disk pre-check, atomic staged swap with rollback), added `uninstall.sh`, `PRIVACY.md`, `THIRD_PARTY_NOTICES.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `.github/SECURITY.md`, `CODEOWNERS`, `dependabot.yml`, `ci.yml`, `codeql.yml`, and SLSA provenance + `hdiutil verify` + draft-then-publish in `release.yml`.

## 0.9.1

### Added & Changed
- Rebranded application and website to **JadeBamboo (传音符箓)** with a 3-section Emerald & Gold capsule HUD, five-pillar bamboo waveform, and 5-language UI (`English`, `简体中文`, `日本語`, `한국어`, `Français`).
- Added Apple Silicon **Local Qwen3-ASR (MLX)** one-click runtime installer and daemon, **3 curated local Whisper Q5 models** (`Large v3 Turbo`, `Small`, `Large v3`) with pinned SHA-256 verification, **LAN GPU Node** Bonjour discovery, **Double-Tap Hands-Free Lock**, **Custom Hotkey Capture**, **Tab Voice Command Mode**, **Target Output Language Auto-Translation**, **15 Regional Accent Profiles**, **18-D On-Device Speaker Voiceprint Filter**, **Deterministic Engineering Unit Normalizer**, **Smart Per-App Auto-Enter Profiles**, **Transcript Inbox** (`50–500` items), and **Clipboard History** (`40` items).

## 0.9.0

### Added
- **Windows 10 / 11 Native Edition (.NET 8 WPF)**: Native Windows client packaged as a self-contained single-file `JadeBamboo.exe` with `WH_KEYBOARD_LL` global Push-to-Talk, `NAudio` 16kHz PCM capture, floating HUD, Settings center, DPAPI secret storage, and resident `whisper-server.exe` support.
- **Top 3 Benchmark Multilingual ASR Deck**:
  1. `#1` **Qwen3-ASR** (`qwen3-asr-flash`, Alibaba DashScope)
  2. `#2` **Local Offline Whisper Large v3 Turbo (Q5)** with Apple Silicon Metal Flash-Attention, 5-minute idle auto-sleep, and 1-click mirror downloads (**ModelScope / HF-Mirror / Hugging Face**)
  3. `#3` **SenseVoice Small / Groq Whisper Turbo / OpenAI / Custom**
- **Auto-Detect Language & Multi-Clause Code-Switching**: Default `Auto-Detect` across Chinese, English, Japanese, Korean & French, with pause-based per-clause auto language detection (`splitByPauses`) for mixed-language dictation.
- **Smart Tone & Pause Punctuation**: Zero-latency linguistic punctuator (`SmartPunctuator`) inferring punctuation from pauses and spoken tone, plus conservative LLM punctuation & phonetic rescue.
- **Auto-Enter after External Paste + Draft Pad**: Optional Auto-Enter in external input fields, clipboard fallback on focus loss, and editable Draft Pad.
- **Native SwiftUI Settings Center**: Emerald & Gold sidebar with Speech Models, LLM Refinement, searchable Dictation History, Custom Vocabulary, Local Adaptive Voice Profile, visual Keycap Hotkey selector, and live macOS Privacy Permission health checks.

### Performance
- Pre-warmed audio graph with zero-allocation `AVAudioPCMBuffer` tap callback, Apple Accelerate `vDSP_rmsqv` SIMD RMS, pure `Int64` VAD silence trimming, 30fps HUD rendering, ephemeral no-disk-cache `URLSession`, and `ESC` instant cancel.

## 0.0.2

### Fixed
- **Cancellation & Clipboard Safety (P1)**: Checked `Task.isCancelled` and focus synchronously before any clipboard write or `Cmd+V` post, kept post-paste restoration uncancellable, and verified `changeCount` around snapshot reads.
- **Fail-Closed Focus Binding & A→B→A Detection (P1)**: Made focus binding fail-closed when frontmost PID is unavailable and observed `NSWorkspace.didActivateApplicationNotification` throughout the session.
- **Keychain Error Propagation & Atomic Settings Save (P1)**: Propagated `OSStatus` errors from `KeychainSecretStore` and persisted Keychain before updating Base URL/Model.
- **LLM Redirect Policy, Truncation & Output Guard (P1/P2/P3)**: Added `StrictRedirectDelegate`, rejected truncated `finish_reason`, and added deterministic conservative-output guard.
- **Fn Monitor & Event Tap Health (P2/P3)**: Tagged synthetic `Cmd+V` events, added `Fn+CapsLock` cancellation, and surfaced monitor-inactive state in the menu bar.

## 0.0.1

### Added
- Initial macOS menu-bar push-to-talk voice dictation app using Apple Speech (`SFSpeechRecognizer`), floating capsule HUD, CJK-safe clipboard injection, and optional OpenAI-compatible LLM refinement.
