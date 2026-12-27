# ASR 模型与推理运行时选型对比（ASR_MODEL_COMPARISON.md）

> 遵守第 20 章决策原则：严禁把滑动窗口/块重编码宣传为原生逐帧流式；严禁将 MLX 当作 Windows 方案；所有未在目标硬件实测的性能均明确标注 `[需要实验]`。

---

## 1. 本地 ASR 候选模型横向对比

| 模型系列 | 语言与中英混合 | 真实流式类型 | 模型体积（量化后） | 中文 CER（公开参考） | CPU-only 可行性 | 许可证 | 综合定位 |
|---|---|---|---|---|---|---|---|
| **Qwen3-ASR 0.6B / 1.7B** | 30 语 + 22 中文方言；**中文与中英混合极强** `[官方文档支持]` | **8s 块缓存混合增量**（块内活跃尾部需重编码，非逐帧因果） `[已由源码验证]` | 0.6B 4-bit ~400 MB；1.7B 4-bit ~1.1 GB | 行业第一梯队 `[官方文档支持]` | 0.6B INT8/ONNX 批处理可行，但高频 300ms 重编码对低端 CPU 压力大 `[需要实验]` | Apache-2.0 | **Apple Silicon (MLX) 首选高精度实验方案**；Windows 需实测 CPU 预算 |
| **sherpa-onnx Streaming Paraformer (ZH-EN 双语)** | 中英双语；中文强、日常英文可、生僻技术词略弱 `[官方文档支持]` | **原生因果块流式（True Incremental）** `[官方文档支持]` | INT8 ~220 MB | 工业级低 CER（AISHELL 等） `[官方文档支持]` | **极佳**（CPU RTF 常见 0.03–0.12，每块 <30ms） `[官方文档支持]` | Apache-2.0 | **Windows CPU-only 首选流式候选 #1**，可零 Python 嵌入 |
| **sherpa-onnx Streaming Zipformer (ZH / ZH-EN)** | 中文 / 中英双语（bilingual-zh-en） | **原生帧/块因果流式（RNN-T / CTC）** `[官方文档支持]` | Small/Medium INT8 **40–130 MB** | 5%–10%（随训练集与规模变化） `[官方文档支持]` | **顶尖**（CPU RTF 0.01–0.05，单核 3–5% 占用） `[官方文档支持]` | Apache-2.0 | **低配电脑 / 极速 Partial 首选**，也可作双模型架构的快速前端 |
| **Whisper Large v3 Turbo / Small (`whisper.cpp` / `faster-whisper`)** | 99 语，多语种覆盖广；中文标点与同音词略逊 Qwen3-ASR | **批处理（非原生流式）**；流式需依赖外部 VAD 切块或滑动窗口重算 `[已由源码验证]` | Small Q5 ~190 MB；Large-v3-turbo Q5 ~547 MB | 中等偏优 | `faster-whisper` INT8 CPU RTF ~0.15–0.35（批处理） `[官方文档支持]` | MIT | 成熟兜底与离线高精度 Final 备选（适合已有 `whisper.cpp` 存量用户） |
| **NVIDIA Parakeet TDT 0.6B v2/v3** | **仅支持英文 (v2) 与 25 种欧洲语言 (v3)，不支持中文！** `[官方文档支持]` | 支持 FastConformer-TDT 流式/极速推理 | INT8 ~600 MB | **不适用中文** | CPU 速度极快 | CC-BY-4.0 | **淘汰出中文主力候选**；仅可作为纯英文/欧洲语言用户可选扩展 |
| **SenseVoiceSmall (FunASR / sherpa-onnx)** | 中/英/日/韩/粤五语极佳，含情感与标点 | **非流式（极短批处理）**，配合 VAD 切句 | INT8 ~230 MB | 中文与多语表现优秀 | 极快（10s 音频 CPU ~70–150ms） | Apache-2.0 | 极适合作为 **CPU-only 快速 Final 精校器** 或云端极速引擎 |

---

## 2. 推理运行时对比

| 运行时 | 支持平台 | 分发体积与复杂度 | 优势 | 局限 | 推荐角色 |
|---|---|---|---|---|---|
| **sherpa-onnx (C API / C# / Swift 绑定)** | macOS + Windows + Linux (ARM64/x64) | 单一动态库 (~15–30 MB)，**零 Python 依赖** | 原生支持 Streaming Paraformer/Zipformer + Silero VAD + 标点模型 + 热词 | 不直接支持 MLX 生态模型 | **跨平台统一 CPU 流式底座（Windows P0 首选，macOS 通用备选）** |
| **Apple MLX (`mlx-audio` / Swift MLX)** | 仅 macOS Apple Silicon | Python venv (~600 MB) 或原生 `mlx-swift` | 统一内存零拷贝，运行 Qwen3-ASR 0.6B/1.7B + Qwen3-1.7B 极快 | **不支持 Windows / Intel Mac** | **Apple Silicon 高精度实验与进阶引擎**（优先调研 `mlx-swift` 摆脱 Python） |
| **ONNX Runtime** | macOS (CoreML EP) + Windows (CPU / DirectML) + Linux | ~20–40 MB 动态库 | 跨平台工业标准，支持 Silero VAD 与 Windows DirectML GPU 加速 | 复杂 LLM-ASR 导出维护成本高 | Silero VAD 统一底座 + Windows 硬件加速 |
| **whisper.cpp (Metal / CPU / Vulkan)** | 全平台 | ~5–15 MB 单二进制 | 现有 VoiceInput 已跑通，生态极其成熟 | 非原生流式 | 现有模型兼容层 & 批处理兜底 |
| **CTranslate2 (`faster-whisper`)** | 全平台 | 需 C++ / Python 绑定 | Whisper INT8 CPU 极快 | 仅限 Whisper/Transformer 批处理 | Benchmark 对照组 |
| **Core ML** | 仅 macOS / iOS (ANE) | 系统原生 | Apple Neural Engine 功耗极低 | 模型转换门槛高，不跨平台 | macOS 长期低功耗探索方向 |

---

## 3. 云端 Streaming ASR 候选对比（可选 Provider，默认不启用）

| Provider | 流式音频输入 | Partial / Final | 中文与中英混合 | 延迟参考 | 计费参考 | 适用场景 |
|---|---|---|---|---|---|---|
| **Alibaba DashScope (Paraformer-realtime / Qwen3-ASR)** | WebSocket 真流式（Paraformer）；Qwen3-ASR 现有 HTTP 批处理 | 原生支持 | 中文与方言、中英混说极强 | ~200–400ms `[官方文档支持]` | 按秒/按 Token，中文性价比极高 | 国内用户可选云端最强引擎 |
| **Deepgram Nova-3 Multilingual** | WebSocket 真流式 `[官方文档支持]` | 原生支持（含智能标点与 Keyterm 提示） | 支持中文，英文及欧语顶尖 | <200–300ms `[官方文档支持]` | ~$0.0058–$0.0092 / 分钟 `[官方文档支持]` | 海外低延迟纯 STT 首选 |
| **OpenAI Realtime / Transcription API** | WebSocket 真流式 | 原生支持 | 中英混说与语境理解极强 | ~300–500ms | 按 Audio Token 计费（较贵，~$0.019+/分钟） `[官方文档支持]` | 已有 OpenAI Key 的高预算用户 |
| **Gemini Live / Multimodal** | WebSocket 实时双向流 | 支持转写与多模态理解 | 多语种强 | 低延迟 `[需要实验]` | 按 Token 计费 | 未来可选实验 Provider |

---

## 4. 分平台实验策略（非预设结论，待 Phase 2 Benchmark 裁决）

- **Apple Silicon Mac**：实验组 `Qwen3-ASR-0.6B (MLX 块缓存流式)` vs 对照组 `sherpa-onnx Streaming Paraformer/Zipformer (CPU/CoreML)` vs `whisper.cpp Large-v3-turbo (Metal 批处理)`。
- **Windows Intel/AMD CPU-only**：实验组 `sherpa-onnx Streaming Paraformer INT8` & `Streaming Zipformer Bilingual INT8` vs 对照组 `Qwen3-ASR-0.6B ONNX INT8` vs `faster-whisper / whisper.cpp Small INT8`。
- **双模型协作实验（Fast Partial + High-Accuracy Final）**：评估 `Streaming Zipformer/Paraformer (实时 Partial)` + `SenseVoiceSmall / Qwen3-ASR (松手快速 Final)` 是否在低配 CPU 上同时实现 <200ms Partial 与顶尖中文 Final 准确率 `[需要实验]`。

---

## 5. 统一 `ASRProvider` 接口规范（跨 Swift / C# / Rust 语义一致）

```swift
public struct ASRCapabilities: OptionSet, Codable, Sendable {
    public let rawValue: UInt32
    public static let audioStreaming       = ASRCapabilities(rawValue: 1 << 0) // 增量音频块输入
    public static let incrementalInference = ASRCapabilities(rawValue: 1 << 1) // 真正因果帧/块增量编码
    public static let partialResults       = ASRCapabilities(rawValue: 1 << 2) // 持续输出 Partial
    public static let stablePrefix         = ASRCapabilities(rawValue: 1 << 3) // 区分 Stable Prefix 与易变尾部
    public static let nativeHotwords       = ASRCapabilities(rawValue: 1 << 4) // 原生热词/Biasing 支持
    public static let endpointing          = ASRCapabilities(rawValue: 1 << 5) // 内置声学/语义断句
    public static let offline              = ASRCapabilities(rawValue: 1 << 6) // 100% 离线可用
}

public protocol ASRProvider: AnyObject, Sendable {
    var id: String { get }
    var capabilities: ASRCapabilities { get }

    func initialize(config: ASRProviderConfig) async throws
    func loadModel(modelId: String) async throws
    func startSession(sessionId: String, options: ASRSessionOptions) async throws
    func pushAudio(sessionId: String, pcm16kMono: Data, timestampMs: UInt64) async throws
    func getPartial(sessionId: String) async -> ASRPartialSnapshot?
    func getStable(sessionId: String) async -> String
    func flush(sessionId: String) async throws
    func finish(sessionId: String) async throws -> ASRFinalResult
    func cancel(sessionId: String) async
    func unloadModel() async
    func shutdown() async
}
```

**强约束**：UI 层、HUD 层与 `DictationSessionController` 仅感知 `ASRProvider` 与 `capabilities` 标志位，**绝不出现针对某个具体模型的分支硬编码**。
