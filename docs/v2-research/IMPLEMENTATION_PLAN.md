# VoiceInput V2.0 分阶段研发路线图（IMPLEMENTATION_PLAN.md）

> 严格执行任务书 §17（P0/P1/P2 优先级）与 §19（7 阶段纪律）：每次代码变更必须具备测试覆盖、清晰变更范围与安全回滚方案；P2 绝不拖累 P0。

---

## 1. 优先级划分总览

- **P0（核心 MVP — 先做到极致稳定）**：跨平台增量音频采集 + Silero VAD ONNX + 真正本地流式 ASR（`sherpa-onnx` CPU 基座 + Apple Silicon Qwen3-ASR 实验通道）+ `TranscriptStateManager` (Partial/Stable/Final) + Preview/Commit 零退格提交 + **密码框/凭据管理器硬拦截** + 基础个人词典与确定性术语/单位纠错 + 模型 SHA-256 管理 + 故障恢复。
- **P1（体验跃迁）**：完整 `ApplicationContextProvider`（AX + Windows UIA）+ 9 大 Mode 系统 + 自我修正引擎 + Snippet 语音模板 + 完整技术单位规范化 + 升级版 Edit Mode（预览确认+撤回）+ 独立 Compose Mode + 可选本地小模型顺稿 + 本地 HTTP/WS API & CLI。
- **P2（生态扩展 — 严禁提前插入）**：独立 Voice Command 系统、插件机制、MCP、IDE 深度扩展、多说话人会议转写、多设备同步。

---

## 2. 七阶段执行计划与门禁

| 阶段 | 核心产出 | 验收门禁（Exit Gate） | 回滚方案 |
|---|---|---|---|
| **Phase 1: 研究与审计**（已完成） | 18 份研究、审计与目标架构文档 (`docs/v2-research/`) | 源码审计与竞品矩阵全部带真实证据，无代码破坏性改动 | 纯文档分支，零代码风险 |
| **Phase 2: 独立 Benchmark**（约 1 周） | `bench/` 独立实验工程 + 130 条多场景语料 + 填满 `BENCHMARK_REPORT.md` | 拿到 M1 Mac 与 Windows CPU-only 的真实 CER / P95 Partial / Final / RTF / RAM 数据，敲定双平台默认模型 | 独立实验目录，不影响主干 |
| **Phase 3: 架构冻结与接口定型**（3–4 天） | 确认重大决策（见 `RISKS_AND_DECISIONS.md` §3），冻结 `ASRProvider`、`TranscriptStateManager`、IPC 与 Mode Schema | 用户拍板核心决策；单元测试覆盖状态机与协议 | 版本化 Schema，旧配置向后兼容 |
| **Phase 4: P0 安全护栏 + 流式原型**（2 周） | ① 立刻补齐 macOS/Windows `SecureInputGuard`（密码框拦截）与剪贴板 Transient 标记；② 接入 Silero VAD ONNX + 有界环形缓冲 + `TranscriptStateManager`；③ 跑通第一个端到端 `sherpa-onnx` 本地真流式原型 | 32+ 现有单测全绿 + 新增流式状态机/防串线/密码框拦截单测；10 分钟连续流式 0 丢帧、0 重复提交 | 通过 Feature Flag (`asrRuntimeV2`) 保留 V1 `whisper.cpp` 一键回退 |
| **Phase 5: 双平台 P0 对齐**（2–3 周） | ① Windows 端内嵌免 Python `sherpa-onnx` + Silero VAD + Windows UIA + 完整剪贴板恢复 + 补齐 Windows 单元测试；② Apple Silicon 接入经 Phase 2 验证的最优流式引擎（Qwen3-ASR MLX 或 sherpa-onnx）与双速语义断句 | macOS 与 Windows 双端 CI 全绿；普通用户双击安装即用（零 Python/Homebrew/CUDA 前置） | 分平台独立 Release 通道，保留上一版稳定 DMG/ZIP |
| **Phase 6: P1 产品体验增强**（3–4 周） | Mode 系统、个人词典 GUI & JSON 导入导出、Snippet、确定性自我修正 & 单位规范化、Edit 预览确认、独立 Compose Mode、可选本地 HTTP API / CLI | 每项特性带独立回归测试与开关，默认 Dictation 延迟回归 ≤5ms | 各管线阶段可独立开关降级 |
| **Phase 7: 稳定性、安全审计与发布**（1–2 周） | 长时间压力测试、Daemon 崩溃恢复演练、内存泄漏排查、第三方安全检查、Sparkle/Win 自动更新、官网与文档同步发布 V2.0 | 连续 7 天日常 Dogfooding 零崩溃、零误贴密码框、零丢字 | 灰度发布 `v2.0.0-beta` 再转正式版 |
