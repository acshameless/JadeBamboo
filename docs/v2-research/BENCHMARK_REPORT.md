# VoiceInput V2.0 Benchmark 基线与实测报告（BENCHMARK_REPORT.md）

> 严格遵守第 20 章第 11 条原则：**“不要未经 Benchmark 就声称达到性能目标”**。
> 本文件记录 Phase 1 阶段已核实的本机环境基线与公开权威参考数据，所有尚未在 Phase 2 独立实验工程中跑完的指标均如实标注 `[需要实验]`，绝不虚构任何实测数字。

---

## 1. 已核实的本地测试硬件环境 `[已由源码验证]`

- **设备代号**：`DEV-MAC-M1`
- **芯片**：Apple M1 (arm64)
- **内存**：16 GB 统一内存 (`17,179,869,184 bytes`)
- **系统**：macOS 27.2.1 (`26B131`)
- **当前 VoiceInput 版本**：`v0.9.1` (Commit `8aab9f2`，32/32 单元测试通过)

---

## 2. 现行 VoiceInput (v0.9.1) 基线架构事实 `[已由源码验证]`

| 维度 | macOS (Local Whisper Large-v3-turbo Q5) | macOS (Apple Speech) | Windows (Local Whisper) |
|---|---|---|---|
| 流式类型 | 批处理（松手后一次性 WAV 提交）+ 并行 Apple Speech 假预览 | 原生流式 | 批处理（无实时预览） |
| 首次 Partial 延迟 | 依赖并行 Apple Speech（与最终模型割裂） | 依赖 Apple 端侧/云端 `[需要实验]` | **N/A（无 Partial）** |
| VAD 实现 | 能量门限 (`FastPCMAudioRecorder.trimSilence`) | Apple 内置 | 能量门限 (`rmsThreshold = 85.0`) |
| 密码框拦截 | **无** | **无** | **无** |
| 音频缓冲上限 | 120s 硬上限（超出静默丢弃） | 系统任务限制 | 120s 硬上限 |

---

## 3. 候选模型公开参考指标 vs 待实测项

| 候选方案 | 运行时 | 真实流式类型 | 公开文档参考性能 `[官方文档支持]` | `DEV-MAC-M1` 实测 | `DEV-WIN-CPU` 实测 |
|---|---|---|---|---|---|
| **M1: Qwen3-ASR-0.6B (4-bit)** | Apple MLX (`macosAsr` 块缓存) | 8s 块缓存混合增量 | `macosAsr` 报告 300–450ms 刷新、中文/中英混合精度第一梯队；4-bit RTF ~0.015–0.05（短块） | `[需要实验]` | 不适用 (仅 macOS) |
| **M4: Streaming Paraformer (ZH-EN INT8)** | `sherpa-onnx` CPU | **原生因果块流式** | INT8 ~220 MB，CPU 远快于实时，中文工业级低 CER | `[需要实验]` | `[需要实验]` |
| **M5: Streaming Zipformer (ZH-EN INT8)** | `sherpa-onnx` CPU | **原生帧/块因果流式** | INT8 ~40–130 MB，CPU RTF 0.01–0.05，单块 <10–30ms，AISHELL CER ~5–10% | `[需要实验]` | `[需要实验]` |
| **M6: Whisper Large-v3-turbo Q5** | `whisper.cpp` (Metal/CPU) | 批处理（非流式） | 547 MB，Metal 批处理快但无真流式 Partial | `[需要实验]` | `[需要实验]` |
| **M7: Whisper Small INT8** | `faster-whisper` CTranslate2 | 批处理（非流式） | CPU RTF ~0.15–0.35（依 AVX2/AVX512） | `[需要实验]` | `[需要实验]` |
| **M8: 双模型 (Zipformer Partial + SenseVoice/Qwen3 Final)** | `sherpa-onnx` + MLX/ONNX | 混合双阶段 | 兼具 <200ms Partial 与高精度 Final 潜力 | `[需要实验]` | `[需要实验]` |
| **M9: Deepgram Nova-3 / DashScope Paraformer** | 云端 WebSocket | 云端真流式 | Nova-3 TTFW <200–300ms (~$0.0058–0.0092/min) | `[需要实验]` | `[需要实验]` |

---

## 4. Phase 2 实测结果填报模板（待执行）

Phase 2 将在独立实验工程中跑完 130 条 Ground Truth 语料并回填下表：

| 方案 | 设备 | 中文 CER | 中英混合 CER | 术语准确率 | 数字单位准确率 | 首次 Partial P50/P95 | Partial 间隔 | Final 延迟 P50/P95 | RTF | 峰值 RAM | 冷启动 | 丢帧/串线/重复 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| M1 (Qwen3-0.6B MLX) | DEV-MAC-M1 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |
| M4 (Paraformer INT8) | DEV-MAC-M1 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |
| M4 (Paraformer INT8) | DEV-WIN-CPU | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |
| M5 (Zipformer INT8) | DEV-WIN-CPU | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |
| M8 (双模型组合) | DEV-WIN-CPU | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |

**决策门禁**：只有当某个方案在目标设备上通过 **RTF ≤ 0.6、首次 Partial P95 ≤ 800ms、丢帧=0、串线=0、重复提交=0** 且中文 CER 优于现行基线时，才允许进入 Phase 4 核心集成。
