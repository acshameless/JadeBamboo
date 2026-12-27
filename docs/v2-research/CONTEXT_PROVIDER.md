# 应用感知与动态上下文系统设计（CONTEXT_PROVIDER.md）

> 核心原则：用系统级 Accessibility API (macOS) 与 UI Automation (Windows) 实现**零截图、有边界、可授权、与具体模型解耦**的轻量场景感知。

---

## 1. `ApplicationContextProvider` 采集范围与平台实现

| 字段 | macOS 实现 (`WorkspaceContextProvider`) | Windows 实现 (`UIAContextProvider`) | 隐私/长度硬限制 |
|---|---|---|---|
| 应用名称 & 标识 | `NSRunningApplication.localizedName` / `bundleIdentifier` | `GetForegroundWindow` → `Process.ProcessName` / 可执行文件路径 | ≤40 字符 |
| 当前窗口标题 | `AXFocusedWindow` → `kAXTitleAttribute` | `AutomationElement.FocusedElement` 顶层窗口 `NameProperty` | ≤60 字符；命中敏感词立即丢弃 |
| 输入框角色与类型 | `AXFocusedUIElement` → `kAXRoleAttribute` / `kAXSubroleAttribute` | `ControlTypeProperty` (`Edit`/`Document`) & `ValuePattern` | 仅提取枚举角色，不存原始对象 |
| **安全输入 / 密码框检测** | **`IsSecureEventInputEnabled()` + `kAXSecureTextFieldSubrole` + 凭据管理器 BundleID 黑名单** | **`IsPasswordProperty == true` + 凭据管理器进程黑名单 (1Password/Bitwarden/KeePassXC)** | **命中即硬阻断，返回 `.blocked`** |
| 选中文本（Edit 用） | `kAXSelectedTextAttribute`（WebView/Electron 仅在触发 Edit 时用无痕 `Cmd+C`） | `TextPattern.GetSelection()`（回退无痕 `Ctrl+C`） | 仅 Edit Mode 启用；单次上限 4,000 字符 |
| 光标前文（可选） | `kAXSelectedTextRangeAttribute` 向前截取（默认关闭，用户显式授权开启） | `TextPattern` 光标前截取（默认关闭） | ≤120 字符；内存中随会话立即销毁 |
| 项目名 / 工作目录 | 仅从 IDE/终端窗口标题解析（绝不扫描磁盘文件） | 同左 | ≤40 字符 |

**严禁默认持续截图**：不引入类似 Aqua Deep Context 的后台屏幕抓图，确保 CPU 零额外开销且彻底规避隐私泄漏风险。

---

## 2. 九大场景分类与默认处理策略

| 场景分类 | 识别依据（BundleID / 进程名 / 控件特征） | 默认处理策略 |
|---|---|---|
| **密码框** | `IsSecureEventInputEnabled` / `AXSecureTextField` / `UIA IsPassword` | **强制阻止录音、阻止读取上下文、零历史缓存** |
| **凭据管理器** | 1Password, Bitwarden, KeePassXC, Apple Passwords, Keychain Access, Dashlane, LastPass, Enpass | **强制阻止** |
| **终端** | Terminal, iTerm2, Warp, Ghostty, Alacritty, Kitty, Windows Terminal, PowerShell, cmd | 映射 `Terminal` Mode（保护命令与参数、禁自动标点与回车） |
| **IDE / 编辑器** | VS Code, Cursor, Windsurf, Xcode, JetBrains, Visual Studio, Antigravity | 映射 `Coding` Mode（保护标识符/路径、禁自动回车） |
| **聊天 / IM** | 微信, Slack, 飞书/Lark, Telegram, Discord, Teams, QQ, 钉钉, iMessage | 映射 `Chat` Mode（口语简洁、允许自动回车） |
| **邮件** | Apple Mail, Outlook, Spark, Thunderbird, 网页邮件标题 | 映射 `Email` Mode（段落清晰、礼貌语气、禁回车） |
| **文档 / 笔记** | Notion, Obsidian, Word, Pages, Google Docs, Typora | 映射 `Document` Mode（规范书面语、禁回车） |
| **搜索框** | `AXSearchFieldSubrole` / Spotlight / Raycast / 浏览器地址栏 | 简短表达、去除末尾句号 |
| **浏览器 / 通用** | Chrome, Safari, Edge, Arc, Firefox 及其他应用 | 根据控件类型与页面标题细分，默认 `General Dictation` |

---

## 3. 上下文生命周期与九类来源优先级

按优先级从高到低组合，总预算硬上限 **≤512 字符**（单次会话结束即释放，TTL ≤ 60s）：
1. **用户选中文本**（仅 Edit Mode）
2. **个人词典与高优自定义热词**（命中当前应用/场景标签优先）
3. **当前应用名称与场景类型**
4. **当前窗口标题 / 项目名**（经敏感词过滤）
5. **当前输入框光标前文**（需用户授权，≤120 字符）
6. **最近 2–3 句同会话语音历史**（用于指代连贯与术语一致性，跨应用切换立即清空）

---

## 4. 上下文与具体模型的解耦路由

`ContextProvider` 输出统一的 `DictationContext` 对象，**绝不直接拼接某个模型的 Prompt**；由各 `ASRProvider` Adapter 和 `TextTransformationPipeline` 各自按能力消费：

- **支持原生热词的流式 ASR**（如 `sherpa-onnx` Modified Beam Search + Hotwords）：Adapter 仅提取 `hotwords`（≤50 词）与权重传入解码器。
- **支持 Prompt Context 的 LLM-ASR**（如 `Qwen3-ASR` / `Whisper initial_prompt`）：Adapter 注入压缩后的热词与主题提示（≤180 字符，避免提示词回声幻觉）。
- **不支持热词的基础 ASR**：忽略前置热词，交由下游 **后处理阶段（个人词典 + 术语纠错 + 可选 LLM）** 统一利用 `DictationContext` 完成纠偏。
