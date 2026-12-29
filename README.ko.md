<p align="center">
  <a href="README.md">English</a> |
  <a href="README.zh-CN.md">简体中文</a> |
  <a href="README.ja.md">日本語</a> |
  <strong>한국어</strong> |
  <a href="README.fr.md">Français</a>
</p>

# JadeBamboo · 전음부록

**macOS 14+** (SwiftUI / AppKit) 및 **Windows 10/11** (.NET 8 WPF)을 위한 로컬 우선·오프라인 지원 다국어 푸시투토크 음성 입력 도구입니다.

🌐 **공식 웹사이트**: [https://voice.shameless.top/?lang=ko](https://voice.shameless.top/?lang=ko) · 📦 **릴리스**: [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) · 🔒 **개인정보**: [PRIVACY.md](PRIVACY.md)

macOS에서는 **`Fn`**, Windows에서는 **`Right Ctrl`**(사용자 지정 가능)을 누른 채 말하고 손을 떼면 문장부호와 기술 단위가 정리된 텍스트가 현재 입력창에 바로 삽입됩니다.

---

## 주요 기능

- **온디바이스 & 멀티 백엔드 ASR**:
  - **로컬 Qwen3-ASR (Apple Silicon MLX, macOS)** — 원클릭 런타임 설치 및 토큰 인증 로컬 데몬(5분 유휴 시 자동 절전).
  - **3종 오프라인 Whisper Q5 모델 (`whisper.cpp`)** — `Large v3 Turbo Q5` (~547 MB, 권장), `Small Q5` (~190 MB), `Large v3 Q5` (~1.08 GB). ModelScope / HF-Mirror / Hugging Face에서 SHA-256 검증 다운로드 지원.
  - **LAN GPU 노드 & 클라우드 ASR (선택 BYOK)** — 로컬 RFC1918 서버(macOS Bonjour 검색) 및 DashScope / SiliconFlow / Groq / OpenAI 연동.
- **오디오 DSP & 로컬 성문 필터**:
  - 16 kHz PCM 수집, DC 제거, 80 Hz 하이패스, AGC 자동 게인. macOS에서는 3회 발화 후 18차원 로컬 성문을 학습해 주변 타인 음성을 필터링합니다(선택 활성화).
- **편집·안전·프라이버시**:
  - **Tab 음성 명령 개작 (macOS)**: 텍스트 선택 후 단축키+`Tab`으로 번역·요약·문체 수정.
  - **기술 단위 정규화 & 5개 국어 스마트 문장부호**: `100 MHz`, `2 GB`, `99.5%` 정규화, 5G·URL·CLI 보호(터미널/IDE 자동 제외).
  - **보수적 AI 교정 (선택)**: XML `<transcript>` 구분자 및 3중 보존 규칙(URL/경로·숫자·부정어)으로 원의 훼손 방지.
  - **비밀번호 입력창 차단 & 앱별 스마트 Enter**: 자동 Enter는 기본 꺼짐이며, 활성화해도 터미널·IDE·문서 앱에서는 자동 차단됩니다. macOS 보안 입력·Windows UIA 비밀번호 칸·1Password/Bitwarden에서는 녹음을 즉시 차단합니다.
  - **인박스(50~500건) & 클립보드 기록(40건)**: 원본/최종본 이중 보관, macOS `0600` 로컬 파일 / Windows DPAPI 암호화 저장.

---

## 빠른 설치

### macOS (Apple Silicon 원라인 설치)

```bash
curl -fsSL https://raw.githubusercontent.com/acshameless/JadeBamboo/main/install.sh | bash
```

또는 [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest)에서 `JadeBamboo-macOS.dmg` 또는 `JadeBamboo-Windows-x64.zip`을 내려받아 `SHA256SUMS.txt`로 검증 후 실행하세요.

> **서명 안내**: 커뮤니티 빌드는 macOS 애드혹 서명(미공증), Windows 미서명 상태입니다. `SHA256SUMS.txt` 검증 후 첫 실행 시 macOS는 우클릭 → 열기, Windows는 추가 정보 → 실행을 선택하세요. macOS 업데이트 후 단축키가 동작하지 않으면 `tccutil reset Accessibility com.voiceinput.app` 실행 후 손쉬운 사용 권한을 다시 허용하세요.

## 소스 빌드 및 제거

```bash
# macOS
make build && make test
make install
bash uninstall.sh --purge   # 앱 및 모든 로컬 데이터 삭제

# Windows (.NET 8 SDK)
pwsh -File windows/build.ps1
```

## 라이선스

MIT — [LICENSE](LICENSE), [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), [PRIVACY.md](PRIVACY.md)를 참고하세요.
