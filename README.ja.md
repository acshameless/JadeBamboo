<p align="center">
  <a href="README.md">English</a> |
  <a href="README.zh-CN.md">简体中文</a> |
  <strong>日本語</strong> |
  <a href="README.ko.md">한국어</a> |
  <a href="README.fr.md">Français</a>
</p>

# JadeBamboo · 伝音符籙

**macOS 14+**（SwiftUI / AppKit）および **Windows 10/11**（.NET 8 WPF）向けの、ローカル優先・オフライン対応・多言語プッシュトゥトーク音声入力アプリです。

🌐 **公式サイト**: [https://voice.shameless.top/?lang=ja](https://voice.shameless.top/?lang=ja) · 📦 **リリース**: [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) · 🔒 **プライバシー**: [PRIVACY.md](PRIVACY.md)

macOS では **`Fn`**、Windows では **`Right Ctrl`**（任意キーに変更可）を長押しして話し、離すだけで句読点や技術単位を整えたテキストを現在の入力欄へ即座に挿入します。

---

## 主な機能

- **オンデバイス & マルチバックエンド ASR**:
  - **ローカル Qwen3-ASR（Apple Silicon MLX、macOS）** — ワンクリックで専用ランタイムを導入し、トークン認証付きローカルデーモンで動作（5分無操作で自動スリープ）。
  - **3 種のオフライン Whisper Q5 モデル（`whisper.cpp`）** — `Large v3 Turbo Q5`（約547 MB・推奨）、`Small Q5`（約190 MB）、`Large v3 Q5`（約1.08 GB）。ModelScope / HF-Mirror / Hugging Face から SHA-256 検証付きでダウンロード可能。
  - **LAN GPU ノード & クラウド ASR（任意 BYOK）** — ローカル RFC1918 サーバー（macOS は Bonjour 検出対応）や DashScope / SiliconFlow / Groq / OpenAI に対応。
- **音声フロントエンド & 声紋フィルタ**:
  - 16 kHz PCM 収録、DC 除去、80 Hz ハイパス、AGC 自動ゲイン制御。macOS では 3 回の発話でローカル 18 次元声紋を学習し、周囲の割り込み音声を除外できます（オプトイン）。
- **生産性・編集・安全設計**:
  - **Tab 音声改写（macOS）**：テキスト選択中にホットキー＋`Tab` で話してその場で翻訳・要約・書き換え。
  - **技術単位の正規化 & 5言語スマート句読点**：`100 MHz`、`2 GB`、`99.5%` を自動整形し、5G・URL・CLI は保護（ターミナル / IDE では自動スキップ）。
  - **保守的 AI 補正（任意）**：XML `<transcript>` 境界と 3 つの保存則（URL/パス・数値・否定極性）で誤改変を防止。
  - **アプリ別安全制御 & パスワード欄遮断**：自動 Enter は既定オフ。オン時でもターミナル・IDE・文書アプリでは自動抑止。パスワード欄や 1Password / Bitwarden では記録自体をブロック。
  - **受信箱（50〜500件）& クリップボード履歴（40件）**：原文/補正の二重保存、0600 ローカル権限（macOS）/ DPAPI 暗号化（Windows）。

---

## クイックインストール

### macOS（Apple Silicon・ワンライン導入）

```bash
curl -fsSL https://raw.githubusercontent.com/acshameless/JadeBamboo/main/install.sh | bash
```

または [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) から `JadeBamboo-macOS.dmg` / `JadeBamboo-Windows-x64.zip` をダウンロードし、`SHA256SUMS.txt` で整合性を検証してください。

> **署名について**：コミュニティビルドは macOS ではアドホック署名（未公証）、Windows では未署名です。SHA-256 を検証のうえ初回は右クリック →「開く」（Windows は「詳細情報 → 実行」）から起動してください。macOS 更新後にキーが反応しない場合は `tccutil reset Accessibility com.voiceinput.app` を実行してアクセシビリティ権限を再許可してください。

## ソースからビルド & アンインストール

```bash
# macOS
make build && make test
make install
bash uninstall.sh --purge   # アプリとローカルデータを完全削除

# Windows (.NET 8 SDK)
pwsh -File windows/build.ps1
```

## ライセンス

MIT — [LICENSE](LICENSE)・[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)・[PRIVACY.md](PRIVACY.md) を参照してください。
