# VoiceInput V2.0 目标系统架构（TARGET_ARCHITECTURE.md）

> 设计原则：本地优先、真正实时流式、跨平台核心一致（Apple Silicon + Windows CPU-only）、模块彻底解耦、隐私硬边界。

---

## 1. 端到端分层架构图

```mermaid
flowchart TB
    subgraph UI["表现层 & 交互层 (macOS SwiftUI/AppKit · Windows WPF)"]
        HK["Global Hotkey & Trigger<br/>(Hold / Toggle / Double-Tap / Cancel)"]
        HUD["Floating Preview HUD<br/>(Stable + Partial 双色渲染 · 零抖动锁宽)"]
        SET["Mode / Vocabulary / Model Manager UI"]
    end

    subgraph CORE["会话编排与核心域 (VoiceInput Core)"]
        SM["Session Orchestrator & State Machine"]
        TSM["Transcript State Manager<br/>(sessionId · revision · stablePrefix · partialTail · finalText)"]
        CTX["Application Context Provider<br/>(AX / UIA · SecureInputGuard · 场景分类)"]
        MODE["Mode & Rule Engine<br/>(Dictation / Coding / Terminal / Edit / Compose)"]
    end

    subgraph AUDIO["实时音频前端 (独立实时线程 · 零推理阻塞)"]
        CAP["16kHz Mono Capture<br/>(AVAudioEngine / WASAPI)"]
        RING["Bounded Ring Buffer<br/>(有界背压 · 丢帧计数)"]
        VAD["Silero VAD v5/v6 ONNX (CPU)<br/>(32ms 帧 · Schmitt 双阈值迟滞)"]
        EP["Dual-Speed Semantic Endpointing<br/>(悬挂词延长 · 投机静音预取)"]
    end

    subgraph ASR["可插拔 ASR 运行时层 (进程内库 或 独立 ASR Daemon)"]
        PROV["Unified ASRProvider Interface"]
        SH["sherpa-onnx Streaming<br/>(Paraformer / Zipformer · CPU)"]
        MLX["Apple MLX / Qwen3-ASR<br/>(Apple Silicon 块缓存流式)"]
        WH["whisper.cpp / SenseVoice<br/>(离线高精度 Final 备选)"]
        CL["Optional Cloud Streaming<br/>(DashScope / Deepgram / OpenAI)"]
    end

    subgraph TEXT["可插拔文本处理管线 (Text Transformation Pipeline)"]
        PIPE["Punctuation → Personal Vocab → Self-Correction<br/>→ Unit Normalizer → Literal Guard → Optional LLM Polish"]
    end

    subgraph DELIV["Text Delivery Layer"]
        INJ["AX/UIA Direct Insert → CJK-Safe Transient Clipboard Paste<br/>→ Focus Verify → Failure Draft Recovery"]
    end

    HK --> SM
    SM --> CTX
    CTX --> MODE
    CAP --> RING --> VAD --> EP
    RING -->|20-40ms PCM Chunk| PROV
    PROV --> SH & MLX & WH & CL
    PROV -->|Partial/Stable/Final| TSM
    TSM --> HUD
    TSM -->|Final Text| PIPE
    MODE --> PIPE
    PIPE --> INJ
```

---

## 2. 会话状态机与防串线设计

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> BlockedSecureInput: SecureInputGuard 命中密码框/凭据管理器
    BlockedSecureInput --> Idle: HUD 提示并拒绝录音

    Idle --> Starting: 热键按下 (分配单调 sessionId)
    Starting --> Streaming: 音频采集 + ASRProvider.startSession 就绪
    Starting --> ErrorRecovery: 权限缺失/设备异常

    Streaming --> Streaming: pushAudio(chunk) → Partial/Stable revision++
    Streaming --> Finalizing: 松开热键 / 语义断句触发
    Streaming --> Cancelling: ESC 或主动取消

    Finalizing --> Transforming: 停止新音频 → flush 尾帧 → finish() 确认 Final
    Transforming --> Delivering: 执行 Text Transformation Pipeline
    Delivering --> Idle: 一次性 Commit 成功 (或焦点变化转存传音符笺)

    Cancelling --> Idle: cancel(sessionId) + 丢弃所有旧 revision 事件
    ErrorRecovery --> Idle: 释放资源 + 重建 Provider 连接
```

### 2.1 `TranscriptStateManager` 协议（严禁简单 Append）

每次会话维护不可变递增状态：
```json
{
  "sessionId": "20261227-0042",
  "revision": 18,
  "state": "streaming",
  "stablePrefix": "今天下午三点我们开会讨论",
  "partialTail": "架构升级方",
  "finalText": null,
  "audioDroppedFrames": 0
}
```
- **Partial**：允许在 `partialTail` 范围内修订，HUD 呈现为 `stablePrefix`（高亮象牙白）+ `partialTail`（柔和半透明，明确告知用户尾部仍在收敛）。
- **Stable**：当连续 2 次解码前缀一致（Local Agreement）或编码器跨越稳定块边界时，将已确认前缀推入 `stablePrefix`，不再回跳。
- **Final**：松手后执行 `停止新输入 → 处理环形缓冲残留样本 → flush() → finish()`，确保最后 100–300ms 尾音零丢失。
- **会话隔离**：任何回调必须严格校验 `event.sessionId == activeSessionId && event.revision > lastRevision`，彻底杜绝旧会话污染或重复提交。

---

## 3. 实时音频与背压设计

- **采集与推理解耦**：采集回调仅将 `Int16` 帧写入无锁/轻量锁 **有界环形缓冲区**（默认容量 8 秒 = 256 KB，超过阈值触发 `audioDroppedFrames` 统计与背压日志，绝不阻塞 CoreAudio/WASAPI 线程）。
- **增量推送**：独立消费者线程每 20–40ms 从环形缓冲取出帧，先经 **Silero VAD ONNX (CPU)** 判定语音活动，再调用 `provider.pushAudio()`。
- **无 120 秒内存墙**：由于音频被增量消费并释放（仅保留最近 30s 滚动窗口供 Final 精校/异常重试），即使连续口述 10 分钟内存也保持恒定。

---

## 4. ASR Daemon 与运行时隔离评估（对应任务书 §12）

**结论：采用「分引擎策略，不为了架构美观强行全拆 Daemon」**：

| 引擎类型 | 推荐部署形态 | 理由 |
|---|---|---|
| **sherpa-onnx (CPU 流式)** | **进程内原生动态库（In-Process FFI）**（首选）或可选独立子进程 | C/C++ 库体积小、延迟零 IPC 开销、安装免 Python；若追求崩溃隔离可封装为单二进制 `voiceinput-asr-worker` 通过 Named Pipe / UDS 通信。 |
| **Apple MLX (Qwen3-ASR / 本地 LLM)** | **独立常驻本地 Daemon (`voiceinput-mlxd`)** | 内存占用 400 MB–1.5 GB，需支持模型热加载、闲置 5 分钟自动卸载、崩溃自动拉起且不拖垮主菜单栏 App。 |

### 4.1 标准化 IPC 协议（Unix Domain Socket on macOS / Named Pipe on Windows，JSON-Lines + 二进制帧）

- 权限隔离：Socket 路径置于用户私有目录，权限 `0600`（Windows 限制当前用户 SID），禁止监听 `0.0.0.0`。
- 消息结构：
  - `{"v":1,"reqId":"r1","cmd":"start_session","sessionId":"s42","mode":"coding","hotwords":[...]}`
  - `{"v":1,"cmd":"push_audio","sessionId":"s42","seq":12,"pcmBase64":"..."}`（高频场景可走共享内存环或二进制长度前缀帧）
  - `{"v":1,"event":"partial","sessionId":"s42","revision":7,"stable":"...","tail":"..."}`
  - `{"v":1,"event":"final","sessionId":"s42","revision":8,"text":"...","latencyMs":180}`
  - `{"v":1,"cmd":"cancel","sessionId":"s42"}`

---

## 5. 本地 API 与扩展能力（P1 规划，对应任务书 §13）

面向开发者与 Raycast/CLI 自动化，P1 提供默认关闭、仅绑定 `127.0.0.1` + 随机 Bearer Token 鉴权的本地 HTTP / WebSocket API：
- `POST /v1/sessions` / `POST /v1/sessions/{id}/audio` / `GET /v1/sessions/{id}/events` (SSE/WS)
- `POST /v1/sessions/{id}/finish` / `POST /v1/sessions/{id}/cancel`
- `GET /v1/models` / `GET /v1/providers` / `GET /v1/health`
- **明确克制**：P0/P1 **不开发** MCP Server、复杂插件市场或会议/知识库 Agent，聚焦核心听写极致体验。
