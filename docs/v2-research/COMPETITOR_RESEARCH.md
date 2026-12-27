# 竞品与参考项目深度调研（COMPETITOR_RESEARCH.md）

> 调研日期：2026-12-27。严格区分「支持本地模型」「支持实时识别」「支持本地实时识别」三件完全不同的事；严禁猜测，所有能力均按核实结果标注。
>
> 能力标注规范：`原生支持` / `通过其他组件实现` / `仅部分模式支持` / `仅云端支持` / `仅离线支持` / `未确认`。

---

## 1. 统一竞品能力矩阵

| 产品 | 跨平台 | 本地 ASR | 实时 Partial | 本地实时 Partial | 应用上下文 | 个人词典 | 文本后处理 / LLM | 语音命令 | 本地 API / CLI |
|---|---|---|---|---|---|---|---|---|---|
| **Aqua Voice** | macOS + Windows + Mobile（原生支持） | 未确认（主力 Avalon 为云端推理） | 原生支持（Realtime 模式） | 仅云端支持 | 原生支持（Deep Context，含屏幕视觉上下文） | 原生支持 | 原生支持（去废话/格式化/Edit Mode） | 仅部分模式支持（如 "Send it" / Edit） | 未确认 |
| **Wispr Flow** | macOS + Windows + iOS + Android（原生支持） | 不支持（仅云端支持） | 仅云端支持 | 不支持 | 原生支持（IDE/聊天/应用风格适配） | 原生支持（Dictionary + Snippets） | 仅云端支持（自动去废话、自我修正、格式化） | 仅部分模式支持 | 不支持（仅系统输入） |
| **Superwhisper** | macOS + Windows + iOS（原生支持） | 原生支持（Whisper / Parakeet） | 仅部分模式支持 | 未确认（本地主力为录完转写） | 原生支持（按应用切换 Mode + 选区/剪贴板） | 原生支持（自定义词表） | 原生支持（ASR 与 LLM 解耦，支持本地/云端 LLM + Mode Prompt） | 仅部分模式支持（通过 Mode/选中编辑） | 未确认 |
| **Willow** | macOS + iOS（Windows 未确认） | 仅部分模式支持（混合云/本地） | 未确认 | 未确认 | 原生支持（风格与写作意图适配） | 原生支持（含团队词库） | 原生支持（区分 Dictation 与 Scribe/Compose） | 未确认 | 未确认 |
| **VoiceInk** (`Beingpax/VoiceInk`) | 仅 macOS 15+（Swift 原生） `[已由源码验证]` | 原生支持（Whisper / 本地模型） | 仅部分模式支持 | 仅部分模式支持 | 原生支持（按应用/窗口规则与选区） | 原生支持 | 原生支持（可插拔 Prompt、独立 `VoiceInkRefineXPC` 进程） `[已由源码验证]` | 仅部分模式支持 | 通过其他组件实现（Local CLI / 工作流） |
| **TypeWhisper** | macOS + Windows + iOS + Android（原生支持） | 原生支持（WhisperKit / sherpa-onnx / Qwen3 / Parakeet / Apple Speech） | 仅部分模式支持（取决于所选引擎） | 仅部分模式支持（通过 sherpa-onnx / 流式引擎） | 原生支持（按应用配置） | 原生支持 | 原生支持（识别与文本处理解耦，支持云端/本地后处理） | 未确认 | 原生支持（本地 HTTP API + CLI + Raycast） |
| **Handy** (`cjpais/Handy`) | macOS + Windows + Linux（Rust + Tauri） `[已由源码验证]` | 原生支持（Whisper + Parakeet V3 + Silero VAD） `[已由源码验证]` | **不支持**（录音结束后转写） `[已由源码验证]` | **不支持**（批处理，非增量流式） `[已由源码验证]` | 不支持（纯转写粘贴） | 未确认 | 不支持（刻意保持单一职责） | 不支持 | 未确认 |
| **OpenWhispr** (`OpenWhispr/openwhispr`) | macOS + Windows + Linux（Electron） `[已由源码验证]` | 原生支持（Whisper / Parakeet CoreML / Metal / Vulkan） `[已由源码验证]` | 仅部分模式支持（云端流式网关支持会议实时） | 未确认 | 原生支持（可选截屏上下文 + 选区原地改写） | 原生支持 | 原生支持（本地/云端 LLM + Assistant 模式） | 仅部分模式支持（Assistant 热键） | 原生支持（Public API + MCP Server） `[已由源码验证]` |
| **WhisPaste** | Windows + macOS + Linux（原生支持） | 原生支持（Whisper / Parakeet TDT） | 未确认（主力为按住/切换录完粘贴） | 未确认 | 仅基础支持 | 未确认 | 通过其他组件实现（可选云端 API） | 不支持 | 未确认 |
| **macosAsr v2.0.0** (`JackweiStud/macosAsr`) | 仅 macOS Apple Silicon（Swift + Python MLX Daemon） `[已由源码验证]` | 原生支持（Qwen3-ASR MLX + Silero ONNX VAD） `[已由源码验证]` | 原生支持（300-450ms 实时更新） `[已由源码验证]` | 原生支持（块缓存混合增量解码） `[已由源码验证]` | 原生支持（`ScreenContextReader` AX 窗口标题+光标前文，默认关闭） `[已由源码验证]` | 原生支持（热加载 Hotwords + 音近纠偏） `[已由源码验证]` | 原生支持（确定性单位规范化 + 可选本地 Qwen3-1.7B 润色/翻译） `[已由源码验证]` | 不支持 | 原生支持（Unix Domain Socket JSON-lines Daemon + CLI Client） `[已由源码验证]` |
| **Dragon Professional** | Windows（macOS 已停更） | 仅离线支持（专有声学/语言模型） | 原生支持 | 原生支持（本地实时） | 原生支持 | 原生支持（行业级专业词典与声学适配） | 原生支持（自动格式化） | 原生支持（强自定义宏与语音命令） | 通过其他组件实现（COM/SDK） |
| **Talon** | macOS + Windows + Linux（原生支持） | 原生支持（Conformer / Wav2Letter / Whisper 插件） | 原生支持 | 原生支持 | 原生支持（按应用/IDE 作用域切换脚本） | 原生支持 | 通过其他组件实现（Python 脚本） | 原生支持（核心能力：可编程命令与音标编码） | 原生支持（Python 脚本扩展） |
| **OS 原生（macOS Dictation / Windows Voice Access）** | 各自单平台 | 原生支持（Apple 端侧 / Windows 离线模型 + Copilot+ NPU Fluid Dictation） | 原生支持 | 原生支持 | 原生支持（系统原生输入框与安全输入区感知） | 极弱 | Windows Fluid Dictation（仅 Copilot+ NPU 本地 SLM 去废话） | 原生支持（换行、标点、选区与界面操控） | 不支持 |

---

## 2. 重点竞品深度拆解与借鉴边界

### 2.1 Aqua Voice（https://aquavoice.com/）`[官方文档支持]`
- **核心机制**：
  1. **模式影响链路**：`Instant` 模式录完一次性输出精修文本；`Realtime` 模式边说边流式上屏并在落后半拍的位置实时清理润色；`Edit` 模式捕获选中文本并用自然语言指令原地替换。
  2. **Deep Context**：在用户授权下短暂读取当前屏幕视觉/应用上下文，用于消除专有名词、代码符号、项目名称的拼写错误；宣传不持久化存储屏幕内容。
  3. **隐私边界**：提供企业 Zero Data Retention 选项，但核心模型（Avalon）为云端托管，不满足纯本地离线刚需。
- **VoiceInput 借鉴与红线**：
  - **借鉴**：场景感知、动态上下文、个人词典、Edit Mode、可配置指令。
  - **红线**：**绝不默认持续截图**；仅通过 macOS Accessibility API / Windows UI Automation 获取受限的窗口标题与光标前文（参考 `macosAsr` 的 `ScreenContextReader`），且默认对密码框/凭据管理器硬拦截。

### 2.2 Wispr Flow（https://wisprflow.ai/）`[官方文档支持]`
- **核心优势**：把“口语 → 可直接发送的书面文本”做到极致：自动去填充词、**自我修正识别**（如“周三开会，不对，周四开会”→“周四开会”）、列表/段落自动结构化、**Snippet 语音快捷模板**、开发者个人词典（`kubectl`、`Vercel` 等大小写与拼写精确映射）。
- **架构短板**：主力完全依赖云端，无法在断网或严格内网/隐私环境运行。
- **VoiceInput 借鉴与红线**：
  - **借鉴**：自我修正处理、Snippet 模板系统、个人词典（支持读音别名与大小写规则）、技术术语保护。
  - **红线**：自我修正与润色**绝不能覆盖原始 ASR Transcript**，必须在历史记录中双轨留存 `rawText` 与 `finalText` 以便溯源与撤回。

### 2.3 Superwhisper & Willow `[官方文档支持]`
- **Superwhisper**：最佳实践是 **ASR 与 LLM 彻底解耦** + **Mode 系统**（每个 Mode 独立绑定 ASR 模型、LLM 模型、Prompt 与触发应用）。
- **Willow**：核心洞见是 **严格区分忠实听写（Dictation）与意图写作（Scribe / Compose）**。说“帮我写一封邮件告诉对方延期”时，Dictation 必须原样记录这段话，只有显式切到 Compose Mode 才扩写成邮件。

### 2.4 开源参考项目（VoiceInk / TypeWhisper / Handy / OpenWhispr / WhisPaste）`[已由源码验证]`
- **Handy (`cjpais/Handy`, 44k★, Rust + Tauri)**：证明了轻量本地部署 + Silero VAD + CPU 友好模型的巨大需求，但源码与 README 明确显示其为 **录完松手再转写（批处理）**，**不是**增量流式，不可混淆。
- **VoiceInk (`Beingpax/VoiceInk`, 7.4k★, Swift)**：独立 `VoiceInkRefineXPC` 进程隔离文本精修的思路非常值得借鉴，避免精修崩溃拖垮主 UI。
- **TypeWhisper**：多本地 ASR Provider 抽象（WhisperKit / sherpa-onnx / Qwen3 / Parakeet）+ 本地 HTTP API / CLI 的架构最贴近 VoiceInput V2.0 的解耦目标。
- **OpenWhispr (`OpenWhispr/openwhispr`, 14.2k★, Electron)**：展示了跨平台 Provider 注册表与 MCP 扩展方向，同时也是**反面教材**——Electron 体积重、且过早扩张到会议、团队空间、笔记与知识库；VoiceInput V2.0 必须克制，把 P0 死磕在核心实时听写。
- **Dragon Professional & Talon**：Dragon 的长期结构化词典与可解释替换规则、Talon 的命令/听写严格边界，分别指导 VoiceInput V2.0 的 P0/P1 词典引擎与 P2 语音命令隔离。

---

## 3. 竞品调研核心结论

1. **市场空白点非常清晰**：市面上几乎没有一款工具同时做到 **“macOS + Windows CPU-only 跨平台” + “真正本地低延迟流式 Partial” + “中文与中英混合高准确” + “场景感知与个人词典” + “零隐私妥协”**。
2. 商业头部（Aqua / Wispr）赢在**上下文、自我修正、词典、模式体验**，但输在**强云端依赖与订阅**；开源头部（Handy / VoiceInk / WhisPaste）赢在**本地轻量**，但输在**多为录完批处理且中文混合体验一般**；`macosAsr` 证明了**中文真流式 + 确定性工程护栏**的巨大威力，但仅限 Apple Silicon macOS。
3. **VoiceInput V2.0 的制胜路径**：以 **本地真流式引擎** 为底座（分平台选型），融合 `macosAsr` 的流式工程护栏 + Superwhisper/Willow 的 Mode 解耦 + Wispr/Aqua 的个人词典/Snippet/场景上下文。
