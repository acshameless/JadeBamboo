# 传音符箓（JadeBamboo）工作原理与全功能使用指南

> 适用于 **macOS 14.0+**（SwiftUI / AppKit 原生）与 **Windows 10/11**（.NET 8 WPF 原生）的本地优先多语种语音输入法器。

---

## 一、整体工作原理与声学管线

JadeBamboo 采用**全局事件监听 + 本机声学前端 + 多路线 ASR + 确定性规则/可选保守 AI 润色 + 焦点与隐私守卫注入**的管线架构：

```text
[1] 触发启阵（Push-to-Talk / 双击免按连录 / Tab 灵识改写）
       │  • macOS：CGEvent Tap 监听 Fn / Right ⌥ / Right ⌘ / Right ⌃ / Left ⌃ / 任意自定义按键
       │  • Windows：WH_KEYBOARD_LL + FIFO Channel（默认 Right Ctrl，自动避让欧洲 AltGr 布局）
       │  • 立即核验安全输入 / 密码框 / 密码管理器（1Password / Bitwarden / KeePassXC 等），命中则闭阵拒录
       ▼
[2] 本机 16 kHz 声学前端与 VAD
       │  • 16 kHz 单声道 PCM 采集（120 秒上限，110 秒胶囊提醒），实时计算 RMS 驱动五柱青竹声波
       │  • VAD 静音裁剪 + 直流偏置消除 + 80 Hz 高通滤噪 + RMS 自动增益（AGC）+ 软限幅
       │  • macOS 可选 18 维本机声纹过滤（说满 3 次激活，自动滤除旁人插话）
       ▼
[3] 多路线 ASR 识别（自动按停顿分段支持五语混说）
       │  • 离线千问 Qwen3-ASR（macOS Apple Silicon MLX，每启动随机令牌鉴权本地守护进程，5 分钟自动休眠）
       │  • 离线 Whisper Q5（whisper-server 常驻 + whisper-cli 兜底，支持 Large v3 Turbo / Small / Large v3 三档模型，SHA-256 校验）
       │  • 局域网算力节点（Bonjour 自动发现或手填 RFC1918 私有 IP）
       │  • 云端多语种 API（阿里云百炼 Qwen3-ASR / 硅基流动 SenseVoice / Groq / OpenAI）
       │  • Apple Speech 兜底（优先 requiresOnDeviceRecognition）
       ▼
[4] 文本规整与可选保守神识润色
       │  • 本机瞬时技术词纠偏（配森→Python、码克当→Markdown 等，避开人名与字面量）
       │  • 可选 LLM 保守润色 / 目标语种自动转译 / Tab 选中文本改写：
       │    XML <transcript> 防注入边界 + URL/路径、阿拉伯数字、否定极性三重守恒校验 + 0ms LRU 缓存
       │  • 确定性工程单位规整（100 MHz / 2 GB / 10–20 ms / 100%，严守 5G 与 CLI）+ 五语智能标点（终端与 IDE 自动跳过）
       ▼
[5] 焦点校验 + 无痕注入与兜底留痕
       │  • 复核前台窗口 PID、窗口标题与安全输入状态（捕获 A→B→A 切窗）
       │  • macOS 临时切换 CJK 输入源为 ASCII 后发送带标签 Cmd+V，粘贴后恢复原输入法与剪贴板
       │  • 粘贴带 Transient/Concealed 无痕标记，不污染第三方剪贴板工具
       │  • 按应用防误发：Auto-Enter 默认关闭；开启后终端/IDE/文档仍自动抑制回车，聊天软件照常秒发
       │  • 切窗或粘贴失败时自动写入传音符笺历史（0600 权限 / DPAPI 加密）并弹出可编辑草稿框，绝不丢字
```

---

## 二、菜单栏与墨玉胶囊状态说明

| 当前状态 | 菜单栏图标 | 屏幕底部墨玉胶囊 | 说明 |
|---|---|---|---|
| **待机** | 黑白青竹麦克风 | 隐藏 | 点击菜单栏可直接点击「开始听写」或展开传音符笺（点即复制） |
| **录音中** | 红色脉冲（尊重系统「减少动态效果」） | 左区法诀名 · 中区五柱青竹声波 · 右区 `mm:ss` 计时 | 按 `Esc` 或组合键随时取消 |
| **灵识指令改写（macOS）** | 紫色脉冲 | 紫色「✦ 灵识指令」胶囊 | 选中文本后按住热键再轻按 `Tab` 触发 |
| **转写 / 润色中** | 琥珀金 | 胶囊切换「凝声成字」或「神识润色」 | macOS 支持多应用真并发，可立即切窗继续下一句 |
| **落字成功 / 提示** | 恢复常态 | 绿色成功提示（或橙红安全/警告提示，停留 2.5–3.2 秒） | 仅在剪贴板真实恢复成功时提示「原剪贴板已保留」 |
| **缺少权限** | 橙色区分图标（锁形=辅助功能，禁麦=麦克风） | 触发时弹出权限引导提示 | 点击菜单栏对应项直达系统隐私设置 |

---

## 三、常用功能速查

1. **首次授权（macOS）**：依次授予**辅助功能**、**麦克风**，以及（若使用 Apple Speech）**语音识别**权限。
   - **自签名升级排查**：覆盖安装新版本后若热键无反应，请在「系统设置 → 隐私与安全性 → 辅助功能」中删掉（`-`）再重新添加 `JadeBamboo`，或在终端运行：
     ```bash
     tccutil reset Accessibility com.voiceinput.app
     ```
2. **自定义热键与外接键盘**：在 **洞府御制 → 通用与热键** 中可选 `Fn`、`Right ⌥`、`Right ⌘`、`Right ⌃`、`Left ⌃` 或录制自定义按键（如 `F5`）；轻快双击热键可进入免按连录，再按一次结束。
3. **传音符笺与剪贴板历史**：支持 50–500 条本地转写记录（保留原文/润色双轨）与 40 条剪贴板旧录，支持搜索、导出与单条/清空删除；关闭「保存传音符笺历史」即可进入无痕模式。
4. **隐私与彻底清理**：完整数据流说明见 [PRIVACY.md](../PRIVACY.md)。在设置页点击 **清空全部本机数据** 或在 macOS 终端执行 `bash uninstall.sh --purge` 即可一键清除密钥、历史、声纹与偏好。

---

## 四、源码构建与测试命令

```bash
# macOS (Swift 5.9+)
make build      # 编译并签名 build/JadeBamboo.app（含多语 .lproj 与 THIRD_PARTY_NOTICES.md）
make test       # 运行 XCTest 单元测试
make install    # 原子替换安装至 /Applications/JadeBamboo.app
make uninstall  # 卸载应用（bash uninstall.sh --purge 同时清空数据）

# Windows (.NET 8 SDK)
pwsh -File windows/build.ps1
```
