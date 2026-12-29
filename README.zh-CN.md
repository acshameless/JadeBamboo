<p align="center">
  <a href="README.md">English</a> |
  <strong>简体中文</strong> |
  <a href="README.ja.md">日本語</a> |
  <a href="README.ko.md">한국어</a> |
  <a href="README.fr.md">Français</a>
</p>

# 传音符箓（JadeBamboo）

为 **macOS 14+**（原生 SwiftUI / AppKit）与 **Windows 10/11**（原生 .NET 8 WPF）打造的本地优先、断网可用、多语种隐私语音输入工具。

🌐 **官网**：[https://voice.shameless.top/?lang=zh](https://voice.shameless.top/?lang=zh) · 📦 **下载发布版**：[GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) · 🔒 **隐私边界**：[PRIVACY.md](PRIVACY.md) · 📖 **深度指南**：[docs/GUIDE.md](docs/GUIDE.md)

macOS 按住 **`Fn`**、Windows 按住 **`Right Ctrl`**（或任意自定义热键）即可随时随地说话，在底部墨玉烫金悬浮胶囊中查看实时五柱青竹声波，松手即刻智能标点、规整工程单位并注入当前输入框。

---

## 核心特性

- **本机离线 + 多路线多语种 ASR**：
  - **离线千问 Qwen3-ASR（Apple Silicon MLX，macOS）** — 一键部署本地运行环境与 4-bit 权重（`mlx-community/Qwen3-ASR-0.6B-4bit`），本机回环守护进程配每启动随机令牌鉴权，闲置 5 分钟自动休眠。
  - **三款精选离线 Whisper Q5 模型（`whisper.cpp`）** — 支持 **魔搭 ModelScope** / **HF-Mirror** / **Hugging Face** 一键下载与强制 SHA-256 校验：
    | 模型 | 体积 | 适用场景 |
    |---|---|---|
    | `Whisper Large v3 Turbo (Q5)` | ~547 MB | 默认推荐：中/英/日/韩/法速度与准确率最佳平衡 |
    | `Whisper Small (Q5)` | ~190 MB | 轻量低内存机型 |
    | `Whisper Large v3 (Q5)` | ~1.08 GB | 复杂术语与重口音最高准确率 |
  - **局域网算力节点（LAN Node）** — 支持发现并直连内网 RFC1918 私有 IP 上的 OpenAI 兼容语音服务（macOS 支持 Bonjour 自动发现）。
  - **云端多语种接口（可选 BYOK）** — 支持阿里云百炼（`qwen3-asr-flash`）、硅基流动（`SenseVoiceSmall`）、Groq、OpenAI 及任意 HTTPS 兼容接口。
  - **多语段停顿切分**：按自然停顿分段识别，中/英/日/韩/法混说各自还原对应语言（macOS 另支持繁体中文 `zh-TW`）。
- **本机声学前端与声纹过滤**：
  - 16 kHz PCM 采集与直流消除、80 Hz 高通滤波、防削波自动增益（AGC）及 120 秒安全缓冲上限（110 秒提醒）。
  - **18 维本机声纹过滤（macOS，可选开启）**：说满 3 次自动在本地建立声纹，过滤旁人插话。
- **高效交互与落字安全**：
  - 支持 **自定义热键**、**轻快双击免按连录**（macOS）与 **`Esc` 瞬时取消**。
  - **灵识指令改写（macOS `Tab`）**：任意软件选中文字后按住热键轻按 `Tab`，开口下达指令（如「译为英文」「改得更简洁」）即可原地替换且不自动回车。
  - **确定性工程单位规整与五语智能标点**：自动转换 `100 MHz`、`2 GB`、`10–20 ms`、`100%`，严格保护 `5G`/`5G-A`、URL、路径与命令行，终端与代码编辑器中自动跳过。
  - **可选保守神识润色与目标语种自动转译**：兼容 DeepSeek / OpenAI / Gemini / 百炼 / Ollama，内置 XML `<transcript>` 防注入边界、URL/数字/否定极性三重守恒校验及 0ms LRU 缓存。
  - **按应用防误发**：松手自动回车**默认关闭**；开启后，终端、IDE 与文档软件仍自动抑制回车，聊天软件照常秒发。
  - **传音符笺（50–500 条）与剪贴板历史（40 条）**：原文/终版双轨留存，切窗或粘贴失败自动弹出可编辑草稿框，遇密码框与密码管理器严格闭阵拦截。

---

## macOS 与 Windows 功能对照

| 能力 | macOS 14+ (Apple Silicon) | Windows 10 / 11 (x64) |
|---|---|---|
| 离线 Whisper（`whisper-server` / `whisper-cli` + SHA-256 校验） | ✅（3 款 Q5 模型） | ✅（`Large v3 Turbo Q5`） |
| 离线千问 Qwen3-ASR（MLX 守护进程） | ✅ | —（可使用百炼云端或局域网节点） |
| 云端 ASR（百炼 / 硅基流动 / Groq / OpenAI / 局域网） | ✅ | ✅ |
| 16 kHz 直流消除 + 80 Hz 高通 + AGC 音频前端 | ✅（`vDSP`） | ✅ |
| 五语智能标点 & 工程单位规整 | ✅ | ✅ |
| 保守 AI 润色（XML 防注入 + 三重守恒 + LRU 缓存） | ✅ | ✅ |
| 密码框与密码管理器强制拦截 | ✅（Secure Input + AX） | ✅（UIA `IsPassword` + 进程拦截） |
| 按应用防误发（终端 / IDE / 文档自动抑制回车） | ✅ | ✅（含 UWP `ApplicationFrameHost`） |
| 多应用并发听写 & 悬浮草稿框 | ✅ | 单会话 + Esc 取消 |
| 选中文字 `Tab` 语音改写 & 目标语种自动转译 | ✅ | 规划中（V2） |
| 双击免按连录 & 18 维本机声纹 & 15 种方言口音 | ✅ | 规划中（V2） |
| 五语界面切换（中 / 英 / 日 / 韩 / 法） | ✅ | 英文界面 |
| 开机自启 & GitHub Releases 版本检查 | ✅（`SMAppService`） | ✅（注册表 Run） |

---

## 快速安装

### macOS 一行终端安装（自动校验 SHA-256）

```bash
curl -fsSL https://raw.githubusercontent.com/acshameless/JadeBamboo/main/install.sh | bash
```

也可前往 [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) 直接下载 `JadeBamboo-macOS.dmg` 或 `JadeBamboo-Windows-x64.zip`，并核对 `SHA256SUMS.txt`：

```bash
# macOS
shasum -a 256 -c SHA256SUMS.txt

# Windows (PowerShell)
Get-FileHash -Algorithm SHA256 JadeBamboo-Windows-x64.zip
```

> **签名透明说明**：社区发布版目前在 macOS 为本地自签名（未经 Apple 公证），在 Windows 为未签名包（首次运行可能触发 SmartScreen 提示）。请先核对 `SHA256SUMS.txt` 再打开：
> - **macOS**：右键点击 `/Applications/JadeBamboo.app` → **打开**，或在「系统设置 → 隐私与安全性」中允许。
> - **Windows**：核验 SHA-256 后点击「更多信息 → 仍要运行」。

> **费用说明（BYOK）**：软件本身完全免费开源（MIT）。本机离线 Whisper、千问 Qwen3 MLX 与 Apple Speech **零费用**；仅在您主动配置云端 ASR 或大模型润色 API Key 时由对应服务商计费。

---

## 常见排查与卸载

- **macOS 升级后热键无响应**：因社区版为自签名，覆盖安装后 macOS 辅助功能权限仍绑定旧签名。请在「系统设置 → 隐私与安全性 → 辅助功能」中移除（`-`）再重新添加 `JadeBamboo`，或执行：
  ```bash
  tccutil reset Accessibility com.voiceinput.app
  ```
- **外接键盘没有 `Fn` 键**：在「洞府御制 → 通用与热键」中切换为 **`Right ⌥`** 或录制任意自定义按键（如 `F5` / `Right ⌃`）。
- **彻底卸载**：
  - **macOS**：运行 `bash uninstall.sh`（仅移除应用，保留模型与配置），或 `bash uninstall.sh --purge`（一并清空本地配置、历史、模型、钥匙串密钥并重置辅助功能权限）。
  - **Windows**：从托盘退出后删除 `JadeBamboo.exe` 与 `%LOCALAPPDATA%\JadeBamboo`（或在偏好设置中点击 **Erase All Local Data**）。

---

## 从源码构建

```bash
# macOS (Swift 5.9+)
make build && make test
make install

# Windows (.NET 8 SDK)
pwsh -File windows/build.ps1
```

## 隐私边界与资源占用

完整数据流说明请参阅 [PRIVACY.md](PRIVACY.md)，安全漏洞披露请参阅 [.github/SECURITY.md](.github/SECURITY.md)。

- **零遥测**：无统计上报、无账号系统。macOS 本地历史与画像文件权限为 `0600` 并排除 Time Machine 备份；Windows 历史与密钥经 DPAPI 加密存放于非漫游 `%LOCALAPPDATA%\JadeBamboo`。
- **轻量运行**：待机仅占 **~35 MB 内存 / 0% CPU**；本地模型闲置 5 分钟自动休眠释放显存/内存。
- **基础硬件要求**：云端 / Apple Speech 仅需双核 CPU + 50 MB 磁盘；离线 Whisper 需 8 GB 内存 + 1.1 GB 可用磁盘；离线千问 Qwen3 MLX 需 Apple Silicon (M1+) + 8 GB 统一内存 + 1.5 GB 可用磁盘。

## 开源协议

MIT — 详见 [LICENSE](LICENSE)、[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 与 [CONTRIBUTING.md](CONTRIBUTING.md)。
