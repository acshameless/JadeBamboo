# 隐私、安全与普通用户免配置分发设计（SECURITY_AND_PRIVACY.md）

> 核心承诺：默认 100% 本地处理；零静默上传；敏感输入区硬拦截；普通用户开箱即用，绝不要求自行安装 Python、CUDA 或 Xcode。

---

## 1. 十二项隐私与安全不变量

| # | 安全要求 | V2.0 工程落地方案 |
|---|---|---|
| 1 | 默认不上传音频 | 默认启用本地流式 Provider（`sherpa-onnx` / `Qwen3-ASR MLX`），首次启动零云端请求。 |
| 2 | 云端 Provider 显式开启 | 云端 ASR / LLM 默认关闭；开启时在 UI 明确标注「音频/文本将发送至 `<host>`」。 |
| 3 | 清晰展示数据流向 | 设置页提供可视化数据流徽章（如 `本地麦克风 → 本机 CPU/GPU → 当前输入框`），并明确是否允许向 LLM 附带个人词库与光标前文（两者均默认关闭）。 |
| 4 | 日志零敏感泄露 | 日志系统仅记录事件类型、耗时、字符数、错误码与 `sessionId`，**严禁打印音频 PCM、转写原文、选中文本、窗口标题或 API Key**。 |
| 5 | 密码框严格阻止 | macOS `IsSecureEventInputEnabled()` + `AXSecureTextField`；Windows UIA `IsPasswordProperty`。命中即拒绝启动录音。 |
| 6 | 凭据管理器严格阻止 | 内置且可扩展黑名单（1Password, Bitwarden, KeePassXC, Apple Passwords, Keychain Access, Dashlane, LastPass, Enpass 等）。 |
| 7 | 音频缓存生命周期 | 音频仅驻留内存有界环形缓冲，会话结束/取消后立即 `zeroize` / 释放；不向磁盘写永久 WAV（仅在 CLI 兜底时写 `0600` 临时文件并在 `defer` 立即删除）。 |
| 8 | 临时文件清理 | 启动时自动清扫上次异常退出遗留的任何 `tmp` 音频/下载碎片文件。 |
| 9 | 模型下载 SHA-256 校验 | 所有模型与运行时二进制必须校验硬编码 `SHA-256`（失败即删除 `.download` 临时文件并自动切换备用镜像源）。 |
| 10 | IPC 与本地 API 隔离 | Daemon Socket 权限 `0600`（Windows 限制当前用户 SID）；本地 HTTP API 默认关闭、仅绑 `127.0.0.1` + 每次启动生成随机 Bearer Token + 校验 `Origin` 防止浏览器 CSRF。 |
| 11 | 崩溃恢复不串线 | 崩溃或 Daemon 重启后生成全新 `epoch/sessionId` 空间，绝不重放上一会话未完成文本。 |
| 12 | Context Provider 最小权限 | 默认仅读取前台应用名与非敏感窗口标题；光标前文默认关闭且硬截断 ≤120 字；**绝不默认持续截屏**。 |

---

## 2. 密钥与网络传输安全

- **凭据存储**：macOS 使用 Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`)；Windows 使用当前用户作用域 DPAPI (`DataProtectionScope.CurrentUser`)。
- **网络防降级**：云端 API 强制 `HTTPS`（仅 `localhost` / RFC1918 局域网节点允许显式 `HTTP`）；禁用跨源 HTTP 重定向 (`StrictRedirectDelegate` / `AllowAutoRedirect = false`)，防止 API Key 通过 302 泄露。

---

## 3. 普通用户免开发工具安装与 Runtime Bootstrap 策略

绝不要求普通用户安装 Python、Homebrew、Xcode、Visual Studio 或 CUDA：

| 平台与引擎 | 分发与引导方案 | 用户体验 |
|---|---|---|
| **Windows (P0 主力：sherpa-onnx CPU + Silero VAD)** | 将 `sherpa-onnx` C-API / ONNX Runtime 原生 `.dll` 直接打入单安装包（约 +25 MB）；首次打开 App 时从 ModelScope / HF-Mirror / HuggingFace 一键下载 INT8 模型并校验 SHA-256。 | **双击安装即用，零 Python、零 CUDA、零命令行。** |
| **macOS (P0 基础：sherpa-onnx 原生动态库)** | 将 `libsherpa-onnx-c-api.dylib` + `libonnxruntime.dylib` 直接打入 `VoiceInput.app/Contents/Frameworks/` 并随 App 签名。 | **拖入 Applications 即用，完全免 Homebrew。** |
| **macOS (Apple Silicon 进阶：Qwen3-ASR MLX)** | 方案 A（优先调研）：使用原生 `mlx-swift` 编译进独立 Swift 子进程，零 Python 依赖；方案 B（过渡方案，借鉴 `macosAsr` `bootstrap_runtime.sh`）：App 内一键后台下载独立 `uv` + 隔离 venv 至 `~/Library/Application Support/VoiceInput/runtime/`，带 `requirements.txt` SHA-256 戳与国内镜像自动回退。 | App 内一键启用并展示进度条，失败自动无感回退至内置 `sherpa-onnx` 流式引擎。 |
| **自动更新** | 保留现有 Version + Commit ID 双核对，P1 升级 macOS 集成 Sparkle（签名验证）与 Windows 自动更新器。 | 一键升级，无需重复命令行安装。 |
