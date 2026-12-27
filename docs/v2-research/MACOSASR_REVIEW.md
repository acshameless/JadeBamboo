# macosAsr v2.0.0 源码级深度研究（MACOSASR_REVIEW.md）

> 研究对象：`https://github.com/JackweiStud/macosAsr` (`v2.0.0`, 2026-12-25，MIT 协议，Python + Swift)。
> 所有结论均基于真实源码检查 `[已由源码验证]`，明确标注文件路径。

---

## 1. 整体架构概览 `[已由源码验证]`

`macosAsr` 采用 **Swift 原生前台菜单栏 App (`MacApp/macosAsrApp/`) + Python MLX 后台常驻 Daemon (`asr_daemon/` + `asr/`)** 的双进程架构：

- **UI 进程 (Swift)**：负责全局热键 (`GlobalHotkeyMonitor.swift`)、浮动 HUD (`FloatingHUDController.swift`)、窗口上下文读取 (`ScreenContextReader.swift`)、注入状态机 (`InjectionStateMachine.swift` / `TextInjector.swift`)、系统音量自动静音 (`SystemAudioMuter.swift`) 与 Daemon 守护 (`DaemonManager.swift`)。
- **ASR Daemon (Python 3.12 + Apple MLX)**：通过 **Unix Domain Socket + JSON-lines 协议** (`asr_daemon/server.py`, `PROTOCOL_VERSION = 1`) 与 Swift 进程通信，封装音频采集 (`sounddevice`)、CPU-only Silero VAD (`asr/vad.py`)、Qwen3-ASR 流式解码 (`asr/streaming_decoder.py`)、双速语义断句 (`asr/endpointing.py`)、确定性技术单位规范化 (`asr/unit_normalizer.py`) 与懒加载本地 `Qwen3-1.7B` 口语顺稿/翻译 (`asr/oral_polisher.py`)。
- **免开发工具部署 (`scripts/bootstrap_runtime.sh`)**：自动下载独立 `uv` 二进制并在 `~/Library/Application Support/macosAsr/venv` 中拉起 Python 3.12 + MLX 依赖（带 `requirements.txt` SHA-256 校验戳与国内镜像 `ghfast.top` 回退），避免要求普通用户手动配 Python 或 Xcode。

---

## 2. 核心问题解答：Qwen3-ASR 究竟如何实现实时 Partial？`[已由源码验证]`

阅读 `asr/streaming_decoder.py` (L1-L105) 可明确得出结论：**`macosAsr` 既不是“朴素的全量滑动窗口重算”，也不是 Zipformer 那种“逐帧因果流式编码器（Native Causal Streaming Encoder）”**，而是针对 Qwen3-ASR 架构量身定制的 **「8 秒块缓存 + 三层 KV Cache 混合增量解码器」**：

| 维度 | `macosAsr` 真实实现 (`asr/streaming_decoder.py`) | 技术定性 |
|---|---|---|
| **Audio Streaming Input** | 是。`sounddevice` 按 20ms (320 samples) 块持续推入队列 (`asr/partial_engine.py`)。 | 真正的流式音频输入 |
| **Feature Extraction** | 增量 Whisper STFT/Mel（`N_FFT=400, HOP=160`，仅计算新到达音频帧 + 4 帧边界余量，同时保持全局 log-mel max 归一化一致）。 | 增量特征提取 |
| **AudioEncoder 推理** | 利用 Qwen3-ASR `AudioEncoder` 的块对角自注意力（每块 `n_window_infer = 800` mel 帧 = **8.0 秒**）：已满的 8 秒块产生不变 Embedding 并缓存；**但当前未满 8 秒的活跃尾部块，在每次 Partial 刷新时仍需重新前向编码！** | **长句跨块增量 + 8s 块内重编码**（非逐帧因果编码器） |
| **Decoder Prefix KV Cache** | 三层前缀 KV Cache：Layer 1 冻结静态 System Prompt（热词 + 动态上下文，每模型最多 2 条 LRU 缓存）；Layer 2 冻结已完成的 8s 音频块 KV 状态；仅对当前活跃尾块及未稳定文本做增量 prefill/decode。 | 块级 KV 缓存加速 |
| **Partial 稳定与 Finalization** | 单调 Assistant 前缀回滚（Monotonic Prefix Rollback）+ 终稿 1-Pass Partial-Draft 投机验证（`verify_speculative_step`），数学上与贪婪解码 bit-exact 一致，将松手/断句后的 Final 延迟压到极低。 | 投机验证快速 Final |

### 2.1 开销与平台迁移现实评估 `[已由源码验证]` / `[需要实验]`

- **在 Apple Silicon (MLX Metal GPU) 上**：对于常见 2–7 秒短句（落在单个 8s 块内），每次 300–450ms 的 Partial 刷新都会重编码当前 0–7s 的活跃尾块；得益于 Apple Silicon 统一内存高带宽与 MLX 4-bit/8-bit 量化，单次耗时可控制在 ~100–250ms（体感流畅）。
- **在 Windows Intel/AMD CPU-only 上**：**不可直接照搬！**
  1. **Apple MLX 仅支持 Apple Silicon macOS**，完全不支持 Windows/x86。
  2. 在纯 CPU 上每 300ms 重复编码 0–8s 的 Transformer 音频块 + 0.6B/1.7B Decoder Prefill，CPU 占用会瞬间打满、风扇狂转且延迟飙升至 >1 秒（除非拆出真正低成本的 CPU 增量编码器如 `sherpa-onnx` Streaming Zipformer/Paraformer）。
  3. **严禁宣传误导**：在 VoiceInput V2.0 文档中，必须明确区分 Qwen3-ASR MLX 的「块缓存重编码流式」与 `sherpa-onnx` Zipformer/Paraformer 的「原生因果帧级流式编码器」。

---

## 3. 最值得 VoiceInput V2.0 直接借鉴的六大工程亮点 `[已由源码验证]`

1. **CPU-only Silero VAD v5/v6 ONNX + Schmitt 双阈值迟滞 (`asr/vad.py`)**：
   - 仅 ~2.2 MB，`onnxruntime` CPU 执行每 32ms 帧仅 ~0.13ms，完全不与 Metal/GPU 争抢算力；高阈值触发语音、低阈值退出语音，彻底消除键盘声误触发与轻声字尾抖动，且无缝降级回 RMS。
2. **双速语义断句 (`asr/endpointing.py`) + 投机静音预取**：
   - 检查句尾是否停在悬挂词（如“的/地/得/因为/所以/然后/and/but/because”）或未闭合括号；若是悬挂词则延长等待静音阈值，避免用户停顿思考时被提前截断；若语义已完整则快速收尾。
3. **确定性技术单位规范化 (`asr/unit_normalizer.py`) + 字面保护区间 (`asr/dictation_safety.py`)**：
   - 纯正则/确定性规则将“一百兆赫兹 → `100 MHz`”“两个 G → `2 GB`”“十到二十毫秒 → `10-20 ms`”，同时精确保护 `5G`/`5G-A`、引号内文本、文件路径、CLI 命令（`git/curl/docker/kubectl/...`）与 `--flag` 参数，**零延迟、零幻觉**。
4. **严格隐私护栏的 `ScreenContextReader.swift`**：
   - 默认关闭；执行前强制校验 `AXIsProcessTrusted()` + `!IsSecureEventInputEnabled()` + 凭据管理器 Bundle ID 黑名单（1Password、Bitwarden、KeePassXC、Apple Passwords、Keychain Access 等）+ 窗口标题敏感词（`password`/`密码`/`私钥`）；长度硬限制（窗口标题 ≤60 字、光标前文 ≤120 字）。
5. **Preview / Commit 分离与 Electron/WebView 自适应策略**：
   - 外部应用不再忍受“先上屏再疯狂 Backspace 覆盖”，而是 HUD 展示稳定草稿，松手/确认后一次性零退格提交终稿，并保留 60 秒内存级未确认终稿恢复。
6. **可选懒加载本地口语顺稿 (`asr/oral_polisher.py`)**：
   - 默认关闭（0 MB 内存、0 ms 延迟）；开启后先走确定性规则去填充词/结巴，再走本地小模型处理自我修正，并附硬性程序化校验（保护数字、单位、术语、否定词），校验不通过自动回退。

---

## 4. 不应照搬的设计与风险

- **不照搬 Python venv 作为 Windows 发行方案**：在普通 Windows 机器上运行时拉起 `uv` + Python venv + 编译扩展极易受杀软拦截、代理超时和 PATH 冲突影响；VoiceInput V2.0 在 Windows 端应优先采用 **零 Python 依赖的原生 C#/C++ + `sherpa-onnx` / ONNX Runtime 动态库**（随安装包直接分发）。
- **不将 Qwen3-ASR 与核心业务强耦合**：`macosAsr` 的流式器深度依赖 `mlx_audio` 内部私有属性 (`_model`, `get_audio_features`, `_build_prompt`)，上游升级易断裂；VoiceInput V2.0 必须通过统一的 `ASRProvider` 抽象隔离具体运行时。
