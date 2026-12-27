# VoiceInput 当前系统架构（CURRENT_ARCHITECTURE.md）

> 审计基准：仓库 `/Users/shameless/Documents/gemini/voice-input`，Commit `8aab9f2`（`v0.9.1`），2026-12-27。
> 证据标注规范：`[已由源码验证]` / `[已由测试验证]` / `[官方文档支持]` / `[尚未验证]` / `[需要实验]`。

---

## 1. 总体拓扑与双端代码结构 `[已由源码验证]`

VoiceInput 目前采用 **双原生桌面端（非共享核心引擎）** 架构，两个平台各自维护独立源码树与音频/ASR/注入管线：

| 维度 | macOS 端 (`Sources/`) | Windows 端 (`windows/`) |
|---|---|---|
| 语言与 UI 框架 | Swift 5.9+ / SwiftUI + AppKit (`LSUIElement`) | C# / .NET 8 WPF (`UseWindowsForms` 托盘) |
| 构建系统 | Swift Package Manager (`Package.swift`) + `Makefile` | `VoiceInput.Windows.csproj`（单文件自包含 EXE） |
| 最低系统 | macOS 14.0+（Apple Silicon 优先） | Windows 10/11 x64 |
| 音频采集 | `AVAudioEngine` (`FastPCMAudioRecorder.swift`, `SpeechRecognizerService.swift`) | `NAudio.Wave.WaveInEvent` (`AudioCaptureService.cs`) |
| 本地 ASR | `whisper-server` / `whisper-cli` (Metal) + `SFSpeechRecognizer` | `whisper-server.exe` / `whisper-cli.exe` (CPU/GPU 取决于用户预置二进制) |
| 云端 ASR | DashScope Qwen3-ASR / OpenAI 兼容 `/audio/transcriptions` / 局域网节点 | DashScope Qwen3-ASR / OpenAI 兼容 `/audio/transcriptions` |
| 实时 Partial | Apple Speech 原生流式；非 Apple 引擎借用并行 `SFSpeechRecognizer` 假预览 | **无实时 Partial**（仅录音结束后批处理） |
| 全局热键 | `CGEvent.tapCreate` (`FnKeyMonitor.swift`)，支持预设与任意键录制 | Win32 `WH_KEYBOARD_LL` (`GlobalHotkeyHook.cs`) |
| 文本注入 | `NSPasteboard` + CJK 切源 (`InputSourceManager`) + `CGEvent` `Cmd+V` / `Return` | `System.Windows.Clipboard` + `SendInput` `Ctrl+V` / `Enter` |
| 密钥存储 | macOS Keychain (`KeychainStore.swift`) | Windows DPAPI (`ProtectedData`, `AppSettings.cs`) |
| 自动化测试 | 32 个 XCTest 用例 (`Tests/VoiceInputTests/VoiceInputTests.swift`) `[已由测试验证]` | **无自动化单元测试** `[已由源码验证]` |
| CI/CD | GitHub Actions (`release.yml`: macOS 15 测试+打包 + Windows 打包) | `windows-build.yml` + `release.yml` |

---

## 2. macOS 端模块边界与数据流 `[已由源码验证]`

```mermaid
flowchart TD
    HK["FnKeyMonitor.swift<br/>(CGEvent Tap · 预设/自定义键/双击连录/Tab)"] --> DSC["DictationSessionController.swift<br/>(多会话状态机 · 焦点绑定 · 串行注入锁)"]
    DSC --> CSR["CompositeSpeechRecognizer.swift<br/>(按 AppSettings.asrEngine 路由)"]

    CSR --> APPLE["SpeechRecognizerService.swift<br/>(SFSpeechRecognizer 真流式)"]
    CSR --> LOCAL["LocalWhisperService.swift<br/>(常驻 127.0.0.1 whisper-server + CLI 兜底)"]
    CSR --> CLOUD["WhisperTranscriptionService.swift<br/>(Qwen3-ASR / SenseVoice / Groq / LAN)"]

    LOCAL --> PCM["FastPCMAudioRecorder.swift<br/>(AVAudioEngine 16kHz PCM + 120s 缓冲<br/>+ 可选并行 SFSpeechRecognizer 预览)"]
    CLOUD --> PCM

    PCM --> DSP["vDSP 前端 + 能量 VAD + 停顿切句<br/>+ SpeakerVoiceprintFilter (18D)"]
    DSP --> LOCAL
    DSP --> CLOUD

    DSC --> LLM["LLMRefiner.swift<br/>(OpenAI 兼容 /chat/completions<br/>0ms LRU 缓存 · 润色/自动转译/指令改写)"]
    LLM --> POST["InstantTermCorrector + SmartPunctuator"]
    POST --> INJ["TextInjector.swift<br/>(CJK 切源 → NSPasteboard → CGEvent Cmd+V/Return → 恢复)"]

    DSC --> HUD["FloatingHUDPanel.swift<br/>(46px 悬浮胶囊 + WaveformView)"]
    DSC --> DRAFT["FloatingDraftPanel.swift<br/>(草稿条 + DictationHistoryStore / ClipboardHistoryStore)"]
```

### 2.1 目录与模块清单 `[已由源码验证]`

- **入口与生命周期**：`Sources/VoiceInput/main.swift`、`Sources/VoiceInputCore/AppDelegate.swift`
- **状态与模型 (`Models/`)**：
  - `ASREngine.swift`（`appleSpeech` / `localWhisper` / `whisperAPI` 枚举与模型目录）
  - `AppSettings.swift`（`UserDefaults` + `KeychainStore` 封装、`targetOutputLanguage`、`autoPressEnter`、`smartAppProfilesEnabled` 等）
  - `RecognitionLanguage.swift`（`RecognitionLanguage` 五语+Auto、`TargetOutputLanguage` 自动转译目标）
  - `PushToTalkKey.swift`（预设键与 `CustomHotkeyConfig`）
  - `PersonalVoiceProfileStore.swift`（15 种中外口音、本地词频学习、18 维声纹向量）
  - `DictationHistoryStore.swift` / `ClipboardHistoryStore.swift`（本地持久化历史，默认 100 条/40 条）
  - `AppStrings.swift`（5 语 `L10n` 字典）
- **核心服务 (`Services/`)**：
  - `FnKeyMonitor.swift`、`DictationSessionController.swift`、`CompositeSpeechRecognizer.swift`
  - `FastPCMAudioRecorder.swift`、`SpeechRecognizerService.swift`、`LocalWhisperService.swift`、`WhisperTranscriptionService.swift`
  - `LocalASRModelManager.swift`（ModelScope / HF-Mirror / HuggingFace 多源下载 + SHA-256 校验）
  - `LANASRDiscoveryService.swift`（Bonjour `_whisper._tcp` / `_asr._tcp` + RFC1918 校验）
  - `SpeakerVoiceprintFilter.swift`（18 维共振峰余弦相似度过滤）
  - `LLMRefiner.swift`、`SmartPunctuator.swift`、`AppProfileRuleEngine.swift`
  - `TextInjector.swift`、`InputSourceManager.swift`、`UpdateChecker.swift`
- **界面层 (`UI/`)**：
  - `FloatingHUDPanel.swift`、`WaveformView.swift`、`FloatingDraftPanel.swift`
  - `MenuBarController.swift`、`SettingsView.swift`、`SettingsViewModel.swift`、`AtelierTheme.swift`

---

## 3. Windows 端模块边界 `[已由源码验证]`

`windows/` 当前为精简版实现（仅 13 个源码文件），与 macOS 存在显著功能断层：

- `windows/App.xaml.cs`：托盘图标 + 快捷键回调 + 串行录音/转写/精修/粘贴流程。
- `windows/Services/AudioCaptureService.cs`：`NAudio` `WaveInEvent` 16 kHz / 16-bit / Mono 采集，120s 缓冲，能量门限 `TrimSilence` + `EncodeWav`。
- `windows/Services/ASRService.cs`：本地 `whisper-server.exe` / `whisper-cli.exe`（仅固定单一模型 `ggml-large-v3-turbo-q5_0.bin`，且**不内置/不自动安装 `whisper.cpp` 二进制**）与云端 Qwen3-ASR / OpenAI 兼容接口。
- `windows/Services/TextInjector.cs`：仅基于 `GetForegroundWindow()` + `Clipboard.SetText` + `SendInput(Ctrl+V / Enter)`，**未接入 Windows UI Automation**。
- `windows/Services/GlobalHotkeyHook.cs`、`LLMRefiner.cs`、`SmartPunctuator.cs`。
- `windows/UI/FloatingHudWindow.xaml(.cs)`、`SettingsWindow.xaml(.cs)`。

---

## 4. 安装、更新与 CI/CD 架构 `[已由源码验证]`

- **macOS 安装**：`install.sh` 从 GitHub Releases 下载 `.dmg` 并校验 `SHA256SUMS.txt`；本地通过 `Makefile`（`swift build -c release` + `PlistBuddy` 写入 `CFBundleGitCommit` + `codesign` ad-hoc 签名）。
- **版本更新检查**：`UpdateChecker.swift` 对比 GitHub Releases 最新 Tag 与 `main` 分支最新 Commit SHA（含无 API 限流 `HEAD /releases/latest` 兜底），仅提示并跳转下载页，**尚无自动静默下载与原地更新**（未集成 Sparkle）。
- **CI/CD**：`.github/workflows/release.yml` 已合并 macOS `swift test` + 打包为单 `macos-15` 任务，并配置 `concurrency` 自动取消 `main` 旧排队任务 `[已由测试验证]`。
