# 可插拔文本处理管线设计（TEXT_TRANSFORMATION_PIPELINE.md）

> 目标：在**零默认 LLM 改写**的前提下，通过确定性规则 + 词典 + 自我修正 + 技术单位规范化 + 严格护栏，让本地直出文本就达到可直接发送的工程级品质。

---

## 1. 八阶段可插拔管线（`TextTransformationPipeline`）

每个阶段均实现统一纯函数接口 `transform(input: PipelineState, context: DictationContext, mode: ModeConfig) async -> PipelineState`，并记录 `auditTrail`（每一步修改了什么、耗时多少 ms），始终保留不可变的 `rawTranscript`：

```mermaid
flowchart LR
    RAW["Raw ASR"] --> S0["0. Literal Span Tagger<br/>(标记 URL/路径/CLI/代码/引号)"]
    S0 --> S1["1. Punctuation<br/>(双速标点 · 终端跳过)"]
    S1 --> S2["2. Snippet & Personal Vocab<br/>(模板展开 · 上下文消歧词典)"]
    S2 --> S3["3. Self-Correction<br/>(口语自我修正裁剪)"]
    S3 --> S4["4. Terminology Fixer<br/>(高频技术词与大小写规范)"]
    S4 --> S5["5. Number & Unit Normalizer<br/>(100 MHz / 2 GB / 5%)"]
    S5 --> S6["6. Context Correction<br/>(结合窗口/光标前文消歧)"]
    S6 --> S7["7. Optional LLM Polish<br/>(默认关闭 · 需通过 Guardrail)"]
    S7 --> FINAL["Final Text"]
```

---

## 2. 自我修正处理器（Self-Correction）

针对口语中最常见的反悔与重说模式，设计**两层处理**：

1. **确定性规则层（P1 默认本地零延迟）**：
   - 识别明确修正标记词：`不对`、`错了`、`应该是`、`不是，是`、`我重新说一下`、`刚才说错了`、`前面那个不算`、`actually`、`I mean`、`scratch that`。
   - 示例处理：
     - 输入：`周三开会，不对，周四开会。` → 识别到相同语义槽位替换（`周三` → `周四`），裁剪前段误说，输出：`周四开会。`
     - 输入：`把这个接口改成 POST，前面那个不算，改成 PUT。` → 输出：`把这个接口改成 PUT。`
   - **保守原则**：若无法高置信度对齐被替换短语（例如长复合句中出现“不对劲”），规则层**不做裁剪**，避免误删有效信息。
2. **可选本地/云端 LLM 层**：仅当用户显式开启顺稿或 Compose Mode 时处理复杂跨句自我修正，同样受下游 Guardrail 保护。

---

## 3. 确定性数字与技术单位规范化（借鉴 `macosAsr` `unit_normalizer.py`）

纯确定性规则执行（< 0.2ms，零幻觉），在非字面保护区间内生效：

| 口语输入 | 规范化输出 | 上下文保护条件 |
|---|---|---|
| `一百兆赫兹` / `两千四百兆赫` | `100 MHz` / `2400 MHz` | 仅限明确物理/工程单位，不猜模糊约数（如“三四十”） |
| `两个 G` / `十六个 G 内存` | `2 GB` / `16 GB 内存` | **严格区分存储与通信**：前后文出现 `内存/显存/硬盘/容量/流量` 时转 `GB`；出现 `5G/5G-A/网络/基站/信号` 时**原样保留 `5G`** |
| `十到二十毫秒` / `五十微秒` | `10–20 ms` / `50 μs` | 支持范围连接词 `到/至/-/~` |
| `百分之五` / `百分之九十九点九` | `5%` / `99.9%` | 避开习语（如“百分百努力”可选保留） |
| `三点五版本` / `二点零版本` | `3.5 版本` / `2.0 版本` | 仅当后接 `版本/版` 或前接 `v/V` |
| `比特每秒` / `千兆比特每秒` | `bps` / `Gbps` | 覆盖 `Hz/kHz/MHz/GHz/ms/μs/ns/KB/MB/GB/TB/dB/mW/mV/mA/fps` |

---

## 4. 技术文本保护与 LLM Guardrail（硬护栏）

### 4.1 字面保护区间（`LiteralSpanProtector`）
在管线第 0 步识别并锁定以下不可篡改区间：
- URL (`https://...`)、邮箱、文件路径 (`/Users/...`, `C:\...`, `./src/...`)
- 常见 CLI 命令与参数（`git`, `docker`, `kubectl`, `curl`, `npm`, `cargo`, `swift`, `pytest`, `--flag`, `-f`）
- 反引号/引号内文本、驼峰/蛇形代码标识符（`DictationSessionController`, `max_tokens`）、版本号（`v2.0.0`）

### 4.2 可选 LLM Polish 的程序化校验（`PolishGuardrail`）
- **默认关闭**（0 MB 额外内存、0 ms 延迟）；支持本地轻量模型（如 Apple Silicon MLX `Qwen3-1.7B` / Ollama）或用户配置的云端 LLM。
- 任何 LLM 润色输出（非 Compose / 非 Edit / 非翻译）必须通过以下**硬性不变量检查**，任一不通过立即自动回退到规则处理结果：
  1. **数字与金额守恒**：原文出现的阿拉伯数字/小数/版本号不得凭空增删或被篡改。
  2. **否定词守恒**：原文中的关键否定语义（`不/没/别/不要/不能/禁止/not/never/don't`）若非明确自我修正，不得被反转。
  3. **字面区间守恒**：所有受保护的 CLI、路径、URL、代码标识符必须原样保留。
  4. **无对话套话与代码块**：禁止出现“以下是修改后的文本：”或多余 Markdown 围栏。
