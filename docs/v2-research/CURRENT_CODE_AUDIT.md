# VoiceInput 当前实现深度代码审计（CURRENT_CODE_AUDIT.md）

> 审计基准：Commit `8aab9f2` (`v0.9.1`)。所有源码级结论均标注文件路径、函数名、行号与证据级别。

---

## 1. 音频处理审计（对应任务书 §1.2）

### 1.1 采集、采样率、声道与重采样 `[已由源码验证]`

- **macOS (`FastPCMAudioRecorder.swift`)**：
  - 使用预热的 `AVAudioEngine` (`prewarm()`, L71-L79)，禁用 `VoiceProcessingIO` 以避免 3ch 聚合设备静音 (`start()`, L109-L112)。
  - Tap 参数：`inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat)` (L163)。
  - 重采样：使用 `AVAudioConverter` 将硬件采样率（如 48 kHz）转为 `16_000 Hz / Int16 / Mono / interleaved` (L143-L150)，输出缓冲动态扩容避免静默截断 (L178-L181)。
  - 内存硬上限：`maxBufferedSamples = 16_000 * 120`（120 秒 ≈ 3.84 MB，L55），超出后静默丢弃后续音频并仅打一次日志 (L210-L216)。
  - 尾部保护：`stop(sessionID:)` 固定 `Task.sleep(65ms)` 等待最后 >3 个 CoreAudio 回调落盘 (L232)。
  - 后处理：松手后在 `LocalWhisperService.stopRecording()` 中一次性执行 `trimSilence`（能量门限 VAD）、`enhanceSpeechForASR`（`vDSP` 去直流 + 80Hz 高通 + 防削波 AGC）和 `splitByPauses`（≥280ms 静音切句）(L133-L157)。
- **Windows (`windows/Services/AudioCaptureService.cs`)**：
  - `WaveInEvent` 直接请求 `16_000 Hz / 16-bit / 1ch`，`BufferMilliseconds = 32` (L25-L29)，无硬件采样率回退重采样。
  - 硬上限同样为 `120s` (`MaxBufferedSamples`, L12)；仅使用简单整型平方和能量 VAD `TrimSilence` (L96-L125)，**缺失 macOS 端的 vDSP 80Hz 高通、AGC 与声纹过滤**。

### 1.2 针对任务书 §1.2 五个核心问题的逐项回答 `[已由源码验证]`

| 核心问题 | 审计结论 | 源码证据 |
|---|---|---|
| 1. 音频是否真正按增量方式传递给模型？ | **仅 Apple Speech 是增量推送；Local Whisper、Cloud ASR 与整个 Windows 端均不是。** | `SpeechRecognizerService.swift` 通过 `recognitionRequest.append(buffer)` 实时喂入；但 `LocalWhisperService.swift:132-203`、`WhisperTranscriptionService.swift`、`windows/Services/ASRService.cs:152-160` 全部是在松手后将整段 WAV 通过 HTTP POST 一次性提交。 |
| 2. 是否存在录音结束后才将完整音频提交给模型的情况？ | **是。** Local Whisper（macOS & Windows）和所有 Cloud ASR（Qwen3-ASR / SenseVoice / Groq / LAN）均属于“按住录音 → 松手后打包完整 WAV 提交”的批处理模式。 | `FastPCMAudioRecorder.swift:230-255` (`stop()` 返回完整 `[Int16]`) → `LocalWhisperService.swift:166-178` (`encodeWAV` → `transcribeViaResidentServer`)；`windows/App.xaml.cs` 调用 `StopAndTrim()` → `EncodeWav()` → `TranscribeAsync()`。 |
| 3. 是否存在反复将全部历史音频送入模型的伪流式实现？ | **当前不存在滑动窗口重复送入，但存在“双引擎割裂的伪预览”**：macOS 在 Local Whisper / Cloud ASR 模式下通过同一 Tap 额外启动一个 `SFSpeechRecognizer` 展示实时草稿 (`provisionalRequest`)，松手后直接丢弃草稿并换成 Whisper/Qwen3 整段批处理结果。 | `FastPCMAudioRecorder.swift:122-141` (`livePreviewRequest?.append(buffer)`)；该预览与最终模型完全不同，且单语种受限、Windows 端完全缺失。 |
| 4. 是否存在音频丢失、缓冲区积压或尾部音频未处理的问题？ | **存在三处隐患**：① 超过 120s 硬上限后直接静默丢弃后续音频；② Windows 端 `StopAndCaptureRaw()` 无尾部等待，立即 `StopRecording()` 可能截断最后 32–64ms 尾音；③ 能量门限 VAD 在键盘敲击/空调噪声下易误判，在极轻声结尾可能裁剪尾音。 | `FastPCMAudioRecorder.swift:210-216`；`windows/Services/AudioCaptureService.cs:37-46`；`AudioCaptureService.cs:96-125`（固定 `rmsThreshold = 85.0`）。 |
| 5. 音频采集线程是否会被模型推理阻塞？ | **不会直接阻塞采集线程，但存在队列串行风险**：macOS 采集在 `audioQueue` (`.userInteractive`)，样本拷贝在 `stateQueue`，Whisper 推理在 `URLSession` / `serverQueue`；但 `FastPCMAudioRecorder.start()` 内部使用 `stateQueue.sync`（主线程调用若与重采样回调竞争会有微秒级等待）。 | `FastPCMAudioRecorder.swift:57-58, 88-96`；`LocalWhisperService.swift:41-42`。 |

---

## 2. 会话状态与文本更新审计（对应任务书 §1.3）`[已由源码验证]`

- **生命周期与并发**：
  - `DictationSessionController.swift` 维护 `inFlightSessions: [UInt64: TrackedSession]` 与 `activeRecordingID: UInt64?`，支持上一条在转写/精修时立刻开启下一条录音，并通过 `isInjecting` 串行锁防止剪贴板碰撞 (L650-L656)。
  - `FnKeyMonitor.swift` 实现按下/松开/双击免按连录/ESC 取消/Tab 切换指令模式（已修复 Tab `isAutoRepeat` 闪烁，L376-L387）。
- **Partial 更新缺陷**：
  - **无 `TranscriptStateManager`（无 `revision`、`stablePrefix`、`finalText` 分层）**：`FloatingHUDPanel.updateTranscript(_:)` (L179-L192) 仅直接覆盖 `textLabel.stringValue`。
  - 虽不是简单 `append`（不会无限重复拼接），但因没有 Stable/Partial 边界与单调前缀修订协议，未来接入真流式模型时无法区分稳定前缀与抖动尾部。
- **Cancel 与旧会话隔离**：
  - `cancelCurrentSession()` 会移除 `inFlightSessions[id]` 并调用 `speechService.cancelRecording(sessionID:)`；后续 `Task` 在每个 `await` 后均校验 `guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil` (L475, L544, L670)，**会话串线防护较完善** `[已由测试验证]`。
  - **缺陷**：对已经在 `whisper-server` HTTP 请求中运行的推理，`cancelRecording` 仅丢弃客户端结果，**未真正向推理服务端发送中断信号**，GPU/CPU 仍会跑完当前推理。
- **松手后的 Finalization**：
  - Apple Speech 路径 (`SpeechRecognizerService.swift`) 存在 `finalResultTimeoutSeconds = 2.0` 超时保护；Local Whisper 路径需等待完整 WAV 编码 + 逐句串行推理 (`LocalWhisperService.swift:164-199`)，**长句松手后等待时间长，无预测性提前解码**。

---

## 3. 文本注入与安全边界审计（对应任务书 §1.4）`[已由源码验证]`

| 审计项 | macOS 现状 (`TextInjector.swift`, `DictationSessionController.swift`) | Windows 现状 (`windows/Services/TextInjector.cs`) |
|---|---|---|
| 原生 AX / UIA 注入 | **未实现**。仅用 AX 判断非文本控件与读取选区/窗口标题，实际注入全部走剪贴板+`Cmd+V`。 | **未实现**。未引用 `UIAutomationClient`，仅用 `GetForegroundWindow()`。 |
| CJK 输入法保护 | 已实现：通过 `InputSourceManager` 临时切至 ASCII，延迟 22ms 后粘贴，450ms 后恢复。 | **未实现**：中文 IME 组合态下可能受影响。 |
| 焦点/窗口变更检测 | 较完善：检测 PID、A→B→A 切窗锁存 (`focusChanged`) 以及 `WindowFocusSignature`（`AXFocusedWindow` + 窗口标题），失败时保存至剪贴板与传音符笺。 | 仅比对 `GetForegroundWindow() == expectedTargetWindow`（同窗口不同子控件/标签页无法感知）。 |
| 剪贴板原有内容恢复 | 已实现：快照多 UTI 数据（2 MB 上限、跳过图片/Promise），比对 `changeCount` 后恢复；但 `NSPasteboard` 写入前未设置 `org.nspasteboard.TransientType` / `ConcealedType` 标记，可能污染第三方剪贴板管理器。 | 仅备份纯文本 (`Clipboard.GetText()`)，**图片/富文本/文件剪贴板会被永久覆盖丢失**。 |
| **密码框 / 安全输入拦截** | **严重缺失！** `WorkspaceFocusTracker.hasEditableTextInputFocus()` (L92-L137) 未调用 `IsSecureEventInputEnabled()`，未检查 `kAXSubroleAttribute == kAXSecureTextFieldSubrole`，也未屏蔽 1Password / Bitwarden / Keychain Access 等凭据管理器！ | **严重缺失！** 未通过 UI Automation 检查 `AutomationElement.IsPasswordProperty`，也未屏蔽密码管理器进程。 |
| 失败恢复机制 | 焦点变化时自动写入 `DictationHistoryStore` + `ClipboardHistoryStore` + `FloatingDraftPanel` 并复制剪贴板。 | 焦点变化时仅弹托盘气泡并复制剪贴板，无本地历史记录持久化。 |

---

## 4. 模型管理、词典与文本处理审计 `[已由源码验证]`

- **模型管理 (`LocalASRModelManager.swift`)**：已支持 ModelScope / HF-Mirror / HuggingFace 三源自动回退与 SHA-256 校验，但底层仍依赖用户机器安装 `whisper-cpp`（通过 Homebrew 或自动安装脚本），Windows 端甚至未内置/自动下载 `whisper-server.exe`。
- **个人词典与规则**：当前仅有 `customVocabulary`（逗号分隔字符串，仅在用户手动开启 `sendVoiceProfileToLLM` 后作为 Prompt 注入）和 `LLMRefiner.applyInstantTermCorrections` 硬编码静态表，**缺少结构化个人词典（读音/别名/场景/大小写）、可解释替换规则、Snippet 模板系统、自我修正处理器与确定性技术单位规范化器**。
- **LLM 边界**：默认关闭（`llmEnabled = false`），但当用户开启「神识润色」或「目标输出语言」时，尚无严格的 Mode 隔离（Dictation / Edit / Compose 未解耦为独立一等公民），且技术文本保护仅依赖 Prompt 与字符长度比例检查，缺少像 `macosAsr` 那样对数字、单位、路径、CLI 命令、否定词的**确定性程序化护栏（Guardrails）**。
