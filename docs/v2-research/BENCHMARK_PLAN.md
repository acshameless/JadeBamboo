# VoiceInput V2.0 Benchmark 评估计划（BENCHMARK_PLAN.md）

> 目标：在进入大规模架构重构（Phase 4）前，用**统一语料、Ground Truth、可重复脚本**在真实目标硬件上实测各候选模型与运行时的准确率、延迟与资源开销，用数据而非宣传页做最终选型。

---

## 1. 测试设备矩阵

| 设备代号 | 硬件规格 | 系统 | 测试定位 |
|---|---|---|---|
| **DEV-MAC-M1** | Apple M1, 16 GB 统一内存（本机实测环境） | macOS 27.2.1 (arm64) | Apple Silicon 主流基线 |
| **DEV-WIN-CPU** | 普通 Intel i5/i7 或 AMD Ryzen 5/7 核显笔记本（无独显 / 禁用 GPU），16 GB RAM | Windows 11 x64 | **Windows CPU-only 必测基线** |
| **DEV-WIN-LOW** | 低配 4 核 CPU / 8 GB RAM 办公机（可选） | Windows 10/11 x64 | 低资源下限验证 |
| **DEV-WIN-GPU** | 主流消费级 GPU（可选对照） | Windows 11 x64 | DirectML / CUDA 可选加速对照 |

---

## 2. 标准化测试语料库（Ground Truth 必含 13 类场景）

建议构建至少 **130 条录音（约 25–35 分钟，16 kHz / 16-bit / Mono WAV）**，每条配精确 Ground Truth JSON（含 `raw_expected`、`normalized_expected`、`domain_terms`、`numbers_units`）：

| 类别 | 条数 | 典型样本特征 |
|---|---|---|
| 1. 普通中文短句 | 15 | 日常聊天、2–6 秒自然语速 |
| 2. 长句中文段落 | 10 | 15–45 秒连续叙述、含自然思考停顿 |
| 3. 中英混合技术讨论 | 15 | “用 Python 写个 script 解析 JSON 然后 push 到 GitHub” |
| 4. 纯英文 | 10 | 邮件、技术文档、常见口音 |
| 5. 专业技术术语 | 15 | Kubernetes, kubectl, Whisper, Qwen3-ASR, DirectML, AXUIElement, SQLite |
| 6. 数字与工程单位 | 10 | “一百兆赫兹”“两个G显存”“5G基站”“十到二十毫秒”“百分之三点五” |
| 7. 人名/公司名/产品名 | 10 | 含词典命中与非命中对照（验证上下文消歧） |
| 8. CLI 与代码片段 | 10 | `git rebase -i HEAD~3`, `curl -fsSL`, `--flash-attn`, `/Users/dev/app` |
| 9. 口语自我修正 | 10 | “周三开会，不对，周四下午三点开会”“删掉，前面那个不算” |
| 10. 不同语速（快/慢） | 8 | 快语速连读 & 慢速思考 |
| 11. 句中长停顿（0.8s–1.8s） | 7 | 验证双速语义断句不提前误切 |
| 12. 背景噪声 | 10 | 机械键盘敲击、风扇/空调底噪、轻度旁人说话（验证 Silero VAD） |
| 13. 长时间连续压力（3–10 分钟） | 3 轮 | 验证内存稳定性、0 丢帧、0 崩溃 |

---

## 3. 候选对比矩阵

| 编号 | 模型 | 运行时 | 测试平台 | 流式类型 |
|---|---|---|---|---|
| **M1** | Qwen3-ASR-0.6B (4-bit / 8-bit) | Apple MLX（块缓存流式） | DEV-MAC-M1 | 8s 块缓存混合增量 |
| **M2** | Qwen3-ASR-1.7B (4-bit) | Apple MLX（块缓存流式） | DEV-MAC-M1 | 8s 块缓存混合增量 |
| **M3** | Qwen3-ASR-0.6B (INT8) | ONNX Runtime CPU | DEV-WIN-CPU / DEV-MAC-M1 | 块重编码 / 批处理对照 |
| **M4** | Streaming Paraformer (ZH-EN INT8) | sherpa-onnx CPU | DEV-MAC-M1 + DEV-WIN-CPU | **原生因果块流式** |
| **M5** | Streaming Zipformer (ZH-EN Small/Med INT8) | sherpa-onnx CPU | DEV-MAC-M1 + DEV-WIN-CPU | **原生帧/块因果流式** |
| **M6** | Whisper Large-v3-turbo (Q5_0) | whisper.cpp (Metal / CPU) | DEV-MAC-M1 + DEV-WIN-CPU | 批处理基线（VoiceInput 现行方案） |
| **M7** | Whisper Small (INT8) | faster-whisper (CTranslate2 CPU) | DEV-WIN-CPU | 批处理对照 |
| **M8** | 双模型组合：`Zipformer/Paraformer (Partial)` + `SenseVoiceSmall / Qwen3-ASR (Final)` | sherpa-onnx + MLX/ONNX | DEV-MAC-M1 + DEV-WIN-CPU | 混合双阶段 |
| **M9** | 云端对照：DashScope Paraformer-realtime / Deepgram Nova-3 | WebSocket Streaming | 双平台 | 云端真流式对照 |

---

## 4. 量化评估指标与工程目标（Target，非现行承诺）

| 指标类别 | 具体指标 | 初步工程目标（主流设备） | 低配 CPU 目标 |
|---|---|---|---|
| **准确率** | 中文 CER / 英文 WER / 中英混合 CER | 中文 CER ≤ 5%（目标），术语准确率 ≥ 90% | 中文 CER ≤ 8% |
| **工程准确** | 数字与单位准确率 / 自我修正准确率 | ≥ 95% / ≥ 85% | 同左 |
| **实时性** | 首次 Partial 延迟 (P50 / P95) | **P95 ≤ 800 ms**（理想 ≤ 400 ms） | P95 ≤ 1000 ms |
| **流畅度** | Partial 更新间隔 | **200–500 ms** | 300–600 ms |
| **收尾速度** | 松手到 Final 落字延迟 (P50 / P95) | P50 ≤ 350 ms，P95 ≤ 700 ms | P95 ≤ 1200 ms |
| **算力效率** | RTF（处理时间 / 音频时长） | **RTF ≤ 0.3**（硬底线 ≤ 1.0） | RTF ≤ 0.6 |
| **资源占用** | 峰值 RAM / 空闲 RAM / 平均 CPU | 空闲 ≤ 60 MB，推理峰值 ≤ 1.5 GB（Windows CPU ≤ 600 MB） | 峰值 ≤ 450 MB |
| **启动速度** | 模型冷启动 / 热启动时间 | 冷启动 ≤ 4 s，热启动 ≤ 200 ms | 冷启动 ≤ 5 s |
| **稳定性** | 10 分钟连续流式丢帧 / 串线 / 重复提交 | **全部严格为 0** | **全部严格为 0** |

---

## 5. 可重复执行方式（Phase 2 独立实验工程）

在仓库外或 `bench/` 独立目录中建立无 UI 依赖的 Harness：
1. 固定 20ms PCM 节拍器按真实 1.0x 语速向各 `ASRProvider` 推送 `pushAudio()`，记录每次 `onPartial` 时间戳与内容，精准测量首次 Partial 延迟、刷新间隔与尾部抖动率（Flicker Rate）。
2. 松手模拟后调用 `flush()` + `finish()`，记录 Final 延迟，自动计算 CER/WER（`jiwer` / 字符编辑距离）、术语命中率、单位规范化准确率，并导出 CSV/Markdown 报告写入 `BENCHMARK_REPORT.md`。
