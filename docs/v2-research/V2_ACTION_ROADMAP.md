# JadeBamboo (VoiceInput) V2.0 精简行动路线图（V2_ACTION_ROADMAP.md）

> **更新说明（2026-12）**：第 1、2、6 项及 Windows 端 UIA 密码框保护、多格式剪贴板恢复、音频 DSP 增强、xUnit 测试套件与 SemVer 更新检查已在 `v0.9.x` 落地；当前墨玉烫金胶囊按用户设计决策采用「法诀名 + 五柱青竹声波 + 纯净计时」三段式展示（不展示易跳动的实时字幕条）。详见 [README.md](README.md)。

> 一页看懂：**哪些竞品精华我们直接吸收、0.9.x 已落地什么、Phase 2 测什么、V2.0 按什么顺序做。**

---

## 一、从竞品中「直接吸收」的 8 项高价值能力（其余一律先砍掉）

| # | 直接吸收的能力 | 借鉴来源 | 给用户带来的直观提升 | 落地阶段 |
|---|---|---|---|---|
| **1** | **密码框与凭据管理器硬拦截 + 剪贴板无痕标记** | `macosAsr` | 在密码框/1Password 中绝不误录误贴；不污染 Paste/Raycast/Win+V 剪贴板历史 | **0.9.x 已立刻落地** |
| **2** | **墨玉烫金状态胶囊 + 实时字幕修复** | 自研官网美学 + `macosAsr` | 胶囊配色与官网统一、左侧清晰状态徽章（聆听/转写/润色/指令/完成）、说话实时出字 | **0.9.x 已立刻落地** |
| **3** | **Silero VAD v5/v6 ONNX (CPU, 2.2 MB)** | `macosAsr` / `Handy` | 彻底滤除键盘声/风扇底噪，轻声字尾不被切，不抢 GPU | **V2.0 P0** |
| **4** | **Apple Silicon 内置 Qwen3-ASR (MLX 块缓存流式)** | `macosAsr` | Mac 上纯本地、真流式、中文与方言/中英混说准确率第一梯队 | **V2.0 P0** |
| **5** | **Windows CPU-only 真流式 (`sherpa-onnx` + `Qwen3-ASR ONNX` 实测择优)** | `TypeWhisper` / `sherpa-onnx` | 普通 Intel/AMD 无独显 Windows 电脑双击安装即用，零 Python/CUDA，真流式出字 | **V2.0 P0** |
| **6** | **确定性技术单位规范化 + 字面保护** | `macosAsr` | 说“一百兆赫兹/两个G内存”秒转 `100 MHz / 2 GB`，同时保护 `5G`、路径、CLI、代码符号 | **V2.0 P0** |
| **7** | **自我修正裁剪 + Snippet 语音模板 + 结构化个人词典** | `Wispr Flow` / `Dragon` | 说“周三开会，不对，周四”直接输出“周四”；一句口令展开会议/日报模板 | **V2.0 P1** |
| **8** | **独立 Mode 系统（忠实听写 vs Edit vs Compose）** | `Superwhisper` / `Willow` | 日常听写绝不乱改原话；需要写邮件/扩写时显式切 Compose；选中改写先预览确认 | **V2.0 P1** |

**明确不做（避免膨胀）**：后台持续截屏（隐私风险高）、会议全流程笔记/团队空间（偏离输入法定位）、过早做 MCP/Agent 市场。

---

## 二、Windows 能不能用 CPU 跑千问 Qwen3-ASR？

**可以，但需要分策略实测择优（Phase 2 核心验证项）：**
- **可行性**：`Qwen3-ASR-0.6B` 支持导出为 **INT8 / INT4 ONNX**，在 Windows 普通 Intel/AMD CPU 上通过 **ONNX Runtime** 运行（不需要 NVIDIA 显卡、不需要 CUDA、也不需要用户装 Python）。
- **关键权衡**：Qwen3-ASR 在纯 CPU 上做高频 300ms 重编码实时 Partial 时 CPU 占用会偏高；而 `sherpa-onnx` Streaming Paraformer / Zipformer 在纯 CPU 上只需 3%–10% 占用即可毫秒级出 Partial。
- **Phase 2 实测目标**：在 Windows CPU-only 机器上对比：
  1. 单模型 `Qwen3-ASR-0.6B ONNX (INT8)` 延迟与 CPU 占用；
  2. 单模型 `sherpa-onnx Streaming Paraformer / Zipformer (INT8)`；
  3. **双模型黄金组合**：`sherpa-onnx` 负责毫秒级实时 Partial 字幕 + `Qwen3-ASR-0.6B ONNX` 负责松手后高精度 Final 终稿（兼顾速度与千问级中文准确率）。

---

## 三、Phase 2（Benchmark）到 V2.0 的清晰四步执行计划

1. **Step 1 — Phase 2 独立 Benchmark（约 1 周）**
   - 在本机 Apple M1 上实测：`Qwen3-ASR-0.6B MLX` vs `sherpa-onnx Paraformer/Zipformer` vs 现行 `whisper.cpp`。
   - 在普通 Intel/AMD Windows CPU-only 上实测：`Qwen3-ASR-0.6B ONNX INT8` vs `sherpa-onnx` vs 双模型组合。
   - 产出真实数据填入 `BENCHMARK_REPORT.md`，敲定 Mac 与 Windows 的默认内置模型。
2. **Step 2 — V2.0 P0 核心流式引擎（2–3 周）**
   - 落地统一 `ASRProvider`、`TranscriptStateManager`（Stable + Partial 双色预览）、Silero VAD ONNX、确定性单位规范化。
   - **Mac 端**：内置 Apple Silicon `Qwen3-ASR` 流式运行时（免用户手动配环境）。
   - **Windows 端**：拉齐为一等公民（内置免 Python 流式运行时 + Windows UI Automation 焦点/密码框检测 + 完整剪贴板恢复 + 自动化单测）。
3. **Step 3 — V2.0 P1 体验跃迁（3 周）**
   - 上线 9 大 Mode、结构化个人词典 GUI/JSON、Snippet 语音模板、自我修正、Edit 预览确认与独立 Compose 模式。
4. **Step 4 — V2.0 稳定发布（1–2 周）**
   - 长时稳定性压测、自动更新升级、官网与文档同步发布 `v2.0.0`。
