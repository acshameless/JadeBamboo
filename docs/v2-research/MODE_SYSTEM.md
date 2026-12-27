# Mode 与场景规则系统设计（MODE_SYSTEM.md）

> 借鉴 Superwhisper、Aqua Voice、Willow、VoiceInk 的核心架构：通过一等公民 `Mode` 对象将「ASR 引擎」「上下文策略」「文本处理」「提交行为」彻底配置化与解耦。

---

## 1. Mode 数据模型定义

```json
{
  "id": "coding",
  "name": "Coding / IDE",
  "isBuiltIn": true,
  "recognitionLanguage": "auto",
  "targetOutputLanguage": "same",
  "asrProviderId": "default",
  "vocabularyProfileIds": ["global", "dev-terms"],
  "contextPolicy": {
    "readAppInfo": true,
    "readWindowTitle": true,
    "readCursorPrefixChars": 120,
    "readSelectedText": true,
    "allowProjectNameHint": true
  },
  "pipeline": {
    "punctuation": true,
    "personalVocabulary": true,
    "selfCorrection": true,
    "unitNormalization": true,
    "literalSpanProtection": true,
    "llmPolish": false,
    "systemPrompt": null
  },
  "outputStyle": "technical_precise",
  "deliveryPolicy": {
    "autoPressEnter": false,
    "preferDirectAX": false,
    "requirePreviewConfirm": false
  },
  "enableVoiceCommands": false,
  "boundAppBundleIds": ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.apple.dt.Xcode"]
}
```

---

## 2. 九大内置模式矩阵

| Mode | 适用场景 | 标点与格式 | 技术文本保护 | 默认 LLM | 自动回车 | 核心特征 |
|---|---|---|---|---|---|---|
| **General Dictation** | 通用日常听写（默认） | 标准标点 | 基础保护 | 关闭 | 跟随全局 | 忠实原话、低延迟 |
| **Technical** | 技术讨论、架构评审 | 标准标点 + 工程单位规范化 | **强保护**（术语/版本/数字） | 可选保守纠错 | 关闭 | 优先匹配开发者词典与工程单位 |
| **Coding** | IDE、代码注释、PR 评审 | 跳过句末句号（可选） | **最高保护**（变量名/路径/代码） | 关闭（防篡改符号） | **强制关闭** | 保留驼峰命名、中英混说技术词 |
| **Terminal** | 终端、SSH、CLI 输入 | **关闭自动标点** | **最高保护**（CLI 命令与 `--flag`） | **强制关闭** | **强制关闭** | 防止自动句号或回车误执行危险命令 |
| **Chat** | 微信、Slack、飞书、Telegram | 自然轻量标点 | 基础保护 | 可选去口语废话 | **开启** | 口语简洁流畅、松手秒发 |
| **Email** | 邮件客户端、商务沟通 | 完整分段与礼貌语气 | 保护日期/金额/人名 | 可选顺稿 | 关闭 | 结构清晰、适合长段落 |
| **Document** | Notion、Obsidian、Word、长文 | 规范书面标点与列表 | 标准保护 | 可选去废话 | 关闭 | 长时连续流式、自动分段 |
| **Compose** | 意图写作 / 邮件与回复起草 | 完整结构化输出 | 保留关键事实与数字 | **必须开启** | 关闭（需确认） | 与 Dictation 严格隔离，显式视觉标识 |
| **Edit** | 选中文本原地改写 / 翻译 | 按指令输出 | 保留未要求修改的术语 | **必须开启** | **强制关闭** | 需读取选区、支持预览确认与撤回 |

---

## 3. 自动匹配与手动覆盖优先级（严格规则）

1. **最高优先级：安全拦截（不可覆盖）** — 密码框与凭据管理器无条件阻断。
2. **第二优先级：用户手动锁定 Mode** — 当用户在菜单栏、HUD 或快捷键中手动选定了某个 Mode（例如手动进入 `Compose` 或 `Technical`），**自动场景识别绝对不能覆盖用户的手动选择**，直到用户切回“自动匹配（Auto）”或会话结束（一次性 Mode 如 Edit 自动退回）。
3. **第三优先级：按应用显式绑定 (`boundAppBundleIds` / Windows 进程名)** — 用户可为任意应用指定固定 Mode。
4. **第四优先级：场景分类器默认映射** — 根据 `ApplicationContextProvider` 返回的场景类型自动映射，兜底为 `General Dictation`。
