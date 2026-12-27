# VoiceInput V2.0 关键问题解答、风险与重大决策（RISKS_AND_DECISIONS.md）

> 本文件直接、明确地回答任务书第 21 章全部 **17 个关键问题**，并汇总推荐架构、模型组合、技术风险与需要用户确认的重大决策。

---

## 1. 第 21 章 17 个关键问题逐一解答

1. **VoiceInput 当前最需要解决的三个技术问题是什么？**
   - **① 密码框与凭据管理器拦截缺失（P0 安全漏洞）**：macOS 未校验 `IsSecureEventInputEnabled()` / `AXSecureTextField`，Windows 未校验 UIA `IsPasswordProperty`。
   - **② 非 Apple 引擎为“松手后批处理”，缺乏真正的跨平台本地增量流式**：Local Whisper 与整个 Windows 端无法在说话时持续向同一模型增量推流，导致松手等待长且 Windows 零实时预览。
   - **③ 缺少 `TranscriptStateManager`（Partial/Stable/Final 状态分层）与 Windows 端严重断层**：Windows 缺少内置运行时、实时预览、UIA 焦点检测、非文本剪贴板恢复与自动化测试。

2. **macOS 和 Windows 是否应该采用不同的 ASR Runtime？**
   - **是，应该采用“统一 `ASRProvider` 接口 + 分平台最优 Runtime 实现”**。Apple Silicon 的统一内存 + MLX GPU 优势在 Windows 上不存在，而 Windows CPU-only 必须依赖轻量原生 C++ 引擎（`sherpa-onnx` / ONNX Runtime）。强行用同一套 Python/MLX 运行时只会导致 Windows 无法运行或安装灾难。

3. **Qwen3-ASR 是否适合成为 Mac 的默认本地模型？**
   - **有极大潜力，但需经 Phase 2 Benchmark 裁决后决定是否设为“默认”**。`Qwen3-ASR-0.6B` 在中文/中英混合与 22 种方言上表现极佳，且 `macosAsr` 已证明在 Apple Silicon MLX 上通过 8s 块缓存可做到 300–450ms 流式更新；但它的代价是 **内存占用（~500 MB–1.2 GB）与 Python/MLX 运行时分发复杂度**。若 `mlx-swift` 能实现零 Python 封装且在 8 GB M1 Mac 上稳控内存，则极适合作为 Apple Silicon 默认高精度引擎；否则建议 **内嵌 `sherpa-onnx` 开箱即用 + 一键开启 Qwen3-ASR MLX 进阶模式**。

4. **Windows CPU-only 最适合什么模型？**
   - **实验首选：`sherpa-onnx` 原生因果流式 INT8 模型（Streaming Paraformer ZH-EN ~220 MB 与 Streaming Zipformer Bilingual ~40–130 MB）**。二者均零 Python、直接随 EXE 分发、CPU RTF 低至 0.01–0.12、单块延迟 <30ms。最终胜出者由 Phase 2 Windows CPU-only 实测 CER 与中英混合表现决定。

5. **是否应该使用双模型实现快速 Partial 和高精度 Final？**
   - **值得在 Phase 2 作为重点对照实验（M8），但不应盲目默认开启双模型**。在低配 Windows CPU 上，`Streaming Zipformer (40 MB, 极速 Partial)` + `SenseVoiceSmall (230 MB, 松手 100ms 精校 Final)` 可能带来最佳性价比；但如果单个 `Streaming Paraformer` 或 `Qwen3-ASR MLX` 已经同时满足低延迟与高准确率，单模型在内存占用、一致性和维护复杂度上完胜双模型。

6. **哪些模型具备真正的增量流式推理？**
   - **真正帧/块级因果增量流式**：`sherpa-onnx` Streaming Zipformer (RNN-T/CTC)、Streaming Paraformer、云端 Deepgram Nova-3 / DashScope Paraformer-realtime。
   - **块缓存混合增量（非逐帧因果）**：`macosAsr` 的 Qwen3-ASR MLX（已满 8s 块缓存，当前 0–8s 尾块每次重编码）。
   - **非流式（纯批处理）**：`whisper.cpp`、`faster-whisper`、SenseVoiceSmall（只能通过 VAD 切句或滑动窗口近似）。

7. **如何实现低延迟 Finalization？**
   - 三管齐下：① 用 **Silero VAD ONNX (CPU)** 精准判定语音结束点；② 借鉴 `macosAsr` 的 **双速语义断句**（非悬挂词快速收尾）与 **投机静音预取**；③ 松手后仅需处理环形缓冲最后 40–100ms 尾帧并执行 `flush()` + 1-Pass 投机验证，而非重算整段音频。

8. **如何解决 Partial 修订和文本稳定问题？**
   - 引入 **`TranscriptStateManager`** 维护单调递增 `revision`，通过 Local Agreement（连续两次前缀一致）或编码器块边界锁定 `stablePrefix`，仅允许 `partialTail` 局部修订；HUD 锁定会话宽度并用主色/弱色区分 Stable 与 Partial，彻底消除文字回跳和胶囊宽度抖动。

9. **是否需要独立 ASR Daemon？**
   - **按引擎分治**：轻量 C++ `sherpa-onnx` 优先 **进程内 FFI**（零 IPC 延迟、单文件分发简单，也可按需封装单二进制 worker）；重型 **Apple MLX (Qwen3-ASR / 本地 LLM)** 则 **必须拆为独立本地 Daemon (`voiceinput-mlxd`)**，实现 5 分钟闲置卸载、崩溃自愈与不拖垮主菜单栏进程。

10. **是否应该引入应用感知？**
    - **必须引入（P0 先做安全拦截，P1 做完整场景分类）**。仅通过 macOS Accessibility API 与 Windows UI Automation 读取应用名、非敏感窗口标题与控件角色（**绝不默认持续截屏**），既能保护密码框、防止终端/IDE 误发回车，又能自动匹配词典与标点策略。

11. **个人词典应该如何设计？**
    - 设计为结构化 `VocabularyEntry`（读音、别名、大小写、场景、应用、上下文关键词、优先级），**高风险音近词强制要求上下文命中才替换**；配套固定替换规则与整句触发的 Snippet 模板；采用版本化 JSON 导入导出，纠错建议必须经用户明确确认后才写入。

12. **如何保护 IDE、终端、URL、命令行和数字？**
    - 在文本处理管线第 0 步用确定性 `LiteralSpanProtector` 锁定 URL、路径、CLI 命令、`--flag`、引号与代码标识符；`Terminal` / `Coding` 模式默认关闭 LLM 改写与自动回车；所有可选 LLM 润色输出必须通过程序化 `PolishGuardrail`（数字守恒、否定词守恒、字面区间守恒），任一不通过即刻自动回退。

13. **Edit / Compose 是否应该成为独立 Mode？**
    - **必须严格独立**。普通 `Dictation` 永远忠实记录用户原话；`Edit` 针对选中文本且带预览确认与原文恢复；`Compose` 针对意图起草且带显式视觉标识与四段可追溯记录，严禁隐式从 Dictation 猜测跳转为 Compose。

14. **如何实现可靠的跨应用文本注入？**
    - 坚持 **Preview / Commit 严格分离**（零 Backspace）；主力采用 **CJK 安全切源 + 带 Transient/Exclude 标记的剪贴板粘贴 + 完整原剪贴板恢复**，同步在原生控件白名单上验证 AX/UIA 直接插入；提交前强制校验焦点/窗口签名，任何异常或切窗自动无损转存剪贴板与传音符笺。

15. **哪些竞品能力值得进入 P0、P1 和 P2？**
    - **P0**：`macosAsr` 的密码框硬拦截 + Silero ONNX VAD + 预览/提交分离；`Handy`/`TypeWhisper` 的免配置本地 CPU 引擎；`VoiceInput` 现有的并发多应用与双端原生体验。
    - **P1**：`Superwhisper` 的 Mode 系统；`Wispr Flow` 的自我修正 + Snippet；`Aqua`/`macosAsr` 的受限 AX/UIA 场景上下文 + 确定性技术单位规范化；`Willow` 的独立 Compose 模式；`TypeWhisper` 的本地 HTTP API/CLI。
    - **P2**：`Talon`/`Dragon` 的独立语音命令系统、插件生态、MCP、会议转写。

16. **哪些能力不值得现在开发？**
    - **持续后台截屏上下文**（隐私与合规风险过高）、**会议全流程/笔记知识库/团队协作空间**（偏离核心听写定位）、**MCP Server 与 Agent 平台**（P2 再议）、**强绑定 NVIDIA CUDA / 手动配 Python 环境**（违背普通用户约束）。

17. **如何在普通 CPU 设备上实现优秀的中文语音输入体验？**
    - **五件套组合**：① 2.2 MB CPU-only Silero VAD 滤除噪声；② `sherpa-onnx` INT8 原生流式 Paraformer/Zipformer（RTF 0.01–0.12，零 GPU 依赖）；③ 确定性前端+后处理（双速标点 + 个人词典 + 自我修正 + 单位规范化，耗时 <1ms）；④ Preview/Commit 零退格注入；⑤ 严格限制后台内存与闲置释放。

---

## 2. 推荐总体方案摘要

- **推荐架构**：双原生轻量 UI（macOS SwiftUI/AppKit + Windows WPF）+ 统一 `ASRProvider` 抽象 + 有界实时音频环 + Silero VAD ONNX + `TranscriptStateManager` + 8 阶段确定性优先文本管线 + `SecureInputGuard` 安全提交层。
- **推荐模型组合（待 Phase 2 Benchmark 最终确认）**：
  - **Windows CPU-only / 低配机**：内嵌 `sherpa-onnx` Streaming Paraformer (ZH-EN INT8) / Streaming Zipformer (INT8)，零 Python 免配置。
  - **Apple Silicon Mac**：内置 `sherpa-onnx` 保底开箱即用 + 可选/默认 `Qwen3-ASR-0.6B` (Apple MLX 块缓存流式) 追求中文与方言极限精度。
  - **可选云端**：DashScope Paraformer-realtime / Qwen3-ASR、Deepgram Nova-3、OpenAI（显式开启）。

---

## 3. 需要用户确认的 4 项重大决策

在进入 **Phase 2（Benchmark）** 与 **Phase 4（代码实现）** 前，请确认以下 4 个关键方向：

1. **决策 A — P0 安全补丁是否立即合入当前 V0.9.x 主干？**
   - 审计发现 macOS 与 Windows 当前均缺失 **密码框 / 凭据管理器拦截**（`R-01`）与剪贴板 `TransientType` 标记（`R-08`）。建议不等 V2.0 大重构，先单独发一个轻量补丁立刻封堵。
2. **决策 B — Apple Silicon 上 `Qwen3-ASR MLX` 的分发形态？**
   - 选项 1：优先评估纯 Swift `mlx-swift`（零 Python、安装包最干净，但开发周期稍长）；
   - 选项 2：先沿用 `macosAsr` 风格的后台自动 `uv` + 隔离 Python venv（最快落地验证流式效果，同时内置 `sherpa-onnx` 保底）。
3. **决策 C — Windows 端是否同步推进为与 macOS 同等的一等公民？**
   - Windows 目前滞后明显（无流式、无 UIA、无单测）；确认是否在 Phase 4–5 投入同等精力，把 `sherpa-onnx` + Silero VAD + UIA 在 Windows 一次拉齐。
4. **决策 D — Phase 2 Benchmark 语料与测试机安排**
   - 本机（Apple M1, 16 GB）可立即搭建 Phase 2 Benchmark 工程实测 `sherpa-onnx`、`whisper.cpp` 与 `Qwen3-ASR MLX`；Windows CPU-only 实测需确认你是否有可用的 Intel/AMD Windows 机器（或使用 GitHub Actions / 虚拟机做 CPU-only 对照）。
