import Foundation

/// Unified App Interface Language across Menu Bar, Settings, and HUD (EN / ZH / JA / KO / FR).
public enum AppUILanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case en = "en"
    case zhHans = "zh-Hans"
    case ja = "ja"
    case ko = "ko"
    case fr = "fr"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .fr: return "Français"
        }
    }

    public static var defaultLanguage: AppUILanguage {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        if preferred.hasPrefix("zh") { return .zhHans }
        if preferred.hasPrefix("ja") { return .ja }
        if preferred.hasPrefix("ko") { return .ko }
        if preferred.hasPrefix("fr") { return .fr }
        return .en
    }
}

/// Centralized, concise, zero-mixed-language UI string catalog.
/// Chinese copy adopts a crisp, refined "青竹小轩 / 凡人修仙传" sensibility — concise and instantly clear.
public enum L10n {
    public static var current: AppUILanguage { AppSettings.shared.uiLanguage }

    public static func t(_ key: String, lang: AppUILanguage? = nil) -> String {
        let l = lang ?? current
        return table[key]?[l] ?? table[key]?[.en] ?? key
    }

    private static let table: [String: [AppUILanguage: String]] = [
        // Brand & Sidebar
        "brand_name": [.en: "JadeBamboo", .zhHans: "青竹传音笺", .ja: "青竹伝音箋", .ko: "청죽전음전", .fr: "JadeBamboo"],
        "brand_sub": [.en: "JADE VOICE SLIP", .zhHans: "青竹凝声 · 念起成章", .ja: "JadeBamboo · 伝音アトリエ", .ko: "JadeBamboo · 보이스 아틀리에", .fr: "ATELIER VOCAL"],
        "tab_engine": [.en: "Voice Engine", .zhHans: "传音法阵", .ja: "音声エンジン", .ko: "음성 엔진", .fr: "Moteur Vocal"],
        "tab_ai": [.en: "AI & Commands", .zhHans: "神识润色", .ja: "AI 補正・指令", .ko: "AI 교정·명령", .fr: "IA & Commandes"],
        "tab_inbox": [.en: "Inbox", .zhHans: "传音符笺", .ja: "受信箱", .ko: "인박스", .fr: "Boîte Vocale"],
        "tab_prefs": [.en: "Preferences", .zhHans: "洞府御制", .ja: "環境設定", .ko: "환경설정", .fr: "Préférences"],
        "sidebar_ai_on": [.en: "AI On", .zhHans: "神识开启", .ja: "AI オン", .ko: "AI 켜짐", .fr: "IA Active"],
        "sidebar_direct": [.en: "Direct", .zhHans: "直出", .ja: "直接入力", .ko: "직접 입력", .fr: "Direct"],

        // Localized Engine Badges
        "eng_whisper": [.en: "Whisper", .zhHans: "离线 Whisper", .ja: "ローカル Whisper", .ko: "로컬 Whisper", .fr: "Whisper Local"],
        "eng_local_qwen3": [.en: "Qwen3 MLX", .zhHans: "离线千问 MLX", .ja: "Qwen3 MLX", .ko: "Qwen3 MLX", .fr: "Qwen3 MLX"],
        "qwen3_local_title": [.en: "Local Qwen3-ASR (Apple Silicon MLX)", .zhHans: "本机千问 Qwen3-ASR（Apple Silicon 流式）", .ja: "ローカル Qwen3-ASR (MLX)", .ko: "로컬 Qwen3-ASR (MLX)", .fr: "Qwen3-ASR Local (MLX)"],
        "qwen3_local_sub": [.en: "Top-ranked Chinese, dialects & mixed-language streaming on Apple Silicon (~400 MB 4-bit, zero API cost).", .zhHans: "中文、22 种方言与中英混说榜首；Apple Silicon 本地实时流式，4-bit 约 400 MB，免手动配 Python。", .ja: "Apple Silicon で動作する高精度多言語ストリーミング (~400 MB)。", .ko: "Apple Silicon 로컬 실시간 스트리밍 (~400 MB).", .fr: "Streaming multilingue natif sur Apple Silicon (~400 Mo)."],
        "qwen3_local_install": [.en: "One-Click Setup", .zhHans: "一键内置安装", .ja: "ワンクリック導入", .ko: "원클릭 설치", .fr: "Installer"],
        "qwen3_local_installing": [.en: "Installing…", .zhHans: "安装中…", .ja: "導入中…", .ko: "설치 중…", .fr: "Installation…"],
        "eng_apple": [.en: "Apple Speech", .zhHans: "系统语音", .ja: "Apple 音声", .ko: "Apple 음성", .fr: "Dictée Apple"],
        "eng_qwen": [.en: "Qwen3-ASR", .zhHans: "千问 ASR", .ja: "Qwen3-ASR", .ko: "Qwen3-ASR", .fr: "Qwen3-ASR"],
        "eng_sensevoice": [.en: "SenseVoice", .zhHans: "SenseVoice", .ja: "SenseVoice", .ko: "SenseVoice", .fr: "SenseVoice"],
        "eng_groq": [.en: "Groq", .zhHans: "Groq", .ja: "Groq", .ko: "Groq", .fr: "Groq"],
        "eng_lan": [.en: "LAN ASR", .zhHans: "局域网模型", .ja: "LAN モデル", .ko: "LAN 모델", .fr: "ASR LAN"],
        "eng_cloud": [.en: "Cloud ASR", .zhHans: "云端接口", .ja: "クラウド ASR", .ko: "클라우드 ASR", .fr: "ASR Cloud"],

        // Localized Recognition Language Chips
        "rec_lang_zh": [.en: "Chinese", .zhHans: "中文", .ja: "中国語", .ko: "중국어", .fr: "Chinois"],
        "rec_lang_en": [.en: "English", .zhHans: "英文", .ja: "英語", .ko: "영어", .fr: "Anglais"],
        "rec_lang_ja": [.en: "Japanese", .zhHans: "日语", .ja: "日本語", .ko: "일본어", .fr: "Japonais"],
        "rec_lang_ko": [.en: "Korean", .zhHans: "韩语", .ja: "韓国語", .ko: "한국어", .fr: "Coréen"],
        "rec_lang_fr": [.en: "French", .zhHans: "法语", .ja: "フランス語", .ko: "프랑스어", .fr: "Français"],
        "target_lang_eyebrow": [.en: "TARGET OUTPUT LANGUAGE", .zhHans: "目标输出语言（自动转译）", .ja: "出力言語（自動翻訳）", .ko: "목표 출력 언어 (자동 번역)", .fr: "LANGUE DE SORTIE (TRADUCTION)"],
        "target_lang_same": [.en: "Same as Spoken", .zhHans: "跟随原语", .ja: "話した言語のまま", .ko: "말한 언어 그대로", .fr: "Langue parlée"],
        "target_lang_need_llm": [.en: "Configure an AI API key in AI & Commands to enable auto-translation.", .zhHans: "需先在「神识润色」中配置大模型 API Key 方可自动转译。", .ja: "自動翻訳には AI 補正タブで API キーを設定してください。", .ko: "자동 번역을 사용하려면 AI 교정 탭에서 API 키를 설정하세요.", .fr: "Configurez une clé API dans IA & Commandes pour traduire."],
        "target_lang_go_llm": [.en: "Configure AI →", .zhHans: "前往配置 →", .ja: "設定へ →", .ko: "설정하기 →", .fr: "Configurer →"],

        // Permission Warnings (Menu Bar & Alerts)
        "perm_ax_needed": [.en: "Accessibility Permission Needed", .zhHans: "需授予辅助功能权限", .ja: "アクセシビリティ権限が必要です", .ko: "손쉬운 사용 권한이 필요합니다", .fr: "Autorisation d'accessibilité requise"],
        "perm_ax_grant": [.en: "Grant Accessibility Permission…", .zhHans: "前往授予辅助功能权限…", .ja: "アクセシビリティを許可…", .ko: "손쉬운 사용 권한 허용…", .fr: "Accorder l'accessibilité…"],
        "perm_tap_inactive": [.en: "Hotkey Monitor Inactive — Check Accessibility", .zhHans: "热键监听未就绪 · 请检查辅助功能", .ja: "キー監視停止中 · 権限を確認", .ko: "단축키 감지 비활성 · 권한 확인", .fr: "Raccourci inactif · Vérifier l'accessibilité"],
        "perm_mic_needed": [.en: "Microphone Permission Needed", .zhHans: "需授予麦克风权限", .ja: "マイク権限が必要です", .ko: "마이크 권한이 필요합니다", .fr: "Autorisation micro requise"],
        "perm_mic_grant": [.en: "Grant Microphone Permission…", .zhHans: "前往授予麦克风权限…", .ja: "マイクを許可…", .ko: "마이크 권한 허용…", .fr: "Accorder le micro…"],
        "perm_sr_needed": [.en: "Speech Recognition Permission Needed", .zhHans: "需授予语音识别权限", .ja: "音声認識権限が必要です", .ko: "음성 인식 권한이 필요합니다", .fr: "Autorisation dictée requise"],
        "perm_sr_grant": [.en: "Grant Speech Recognition Permission…", .zhHans: "前往授予语音识别权限…", .ja: "音声認識を許可…", .ko: "음성 인식 권한 허용…", .fr: "Accorder la dictée…"],

        // Draft Pad
        "draft_hint": [.en: "Edit, delete, or press ⌘V to paste", .zhHans: "可直接编辑、删去，或 ⌘V 粘贴", .ja: "編集・削除または ⌘V で貼り付け", .ko: "편집·삭제 또는 ⌘V로 붙여넣기", .fr: "Éditer, supprimer ou ⌘V pour coller"],
        "draft_delete": [.en: "Delete", .zhHans: "删去", .ja: "削除", .ko: "삭제", .fr: "Supprimer"],
        "draft_copy": [.en: "Copy", .zhHans: "复制", .ja: "コピー", .ko: "복사", .fr: "Copier"],
        "draft_copied": [.en: "Copied", .zhHans: "已复制", .ja: "コピー済み", .ko: "복사됨", .fr: "Copié"],

        // Menu Bar
        "menu_hold": [.en: "Hold", .zhHans: "按住", .ja: "長押し", .ko: "길게 누름", .fr: "Maintenir"],
        "menu_rec_lang": [.en: "Recognition Language", .zhHans: "听音语种", .ja: "認識言語", .ko: "인식 언어", .fr: "Langue de dictée"],
        "menu_target_lang": [.en: "Output Language", .zhHans: "目标输出语言", .ja: "出力言語", .ko: "출력 언어", .fr: "Langue de sortie"],
        "menu_ai_refine": [.en: "AI Refinement", .zhHans: "神识润色", .ja: "AI 保守補正", .ko: "AI 보수 교정", .fr: "Affinage IA"],
        "menu_inbox": [.en: "Inbox & Clipboard", .zhHans: "传音符笺（点即复制）", .ja: "履歴・クリップボード", .ko: "기록·클립보드", .fr: "Historique & Copie"],
        "menu_clipboard_header": [.en: "Clipboard History", .zhHans: "── 剪贴板旧录（点即还原）──", .ja: "── クリップボード履歴 ──", .ko: "── 클립보드 기록 ──", .fr: "── Presse-papiers ──"],
        "menu_open_inbox": [.en: "Open Full Inbox…", .zhHans: "展开完整传音符笺…", .ja: "すべての履歴を開く…", .ko: "전체 기록 열기…", .fr: "Ouvrir tout…"],
        "menu_settings": [.en: "Settings…", .zhHans: "洞府御制…", .ja: "設定…", .ko: "설정…", .fr: "Réglages…"],
        "menu_check_updates": [.en: "Check for Updates…", .zhHans: "查探新版…", .ja: "アップデート確認…", .ko: "업데이트 확인…", .fr: "Mises à jour…"],
        "menu_about": [.en: "About JadeBamboo", .zhHans: "关于青竹传音笺", .ja: "青竹伝音箋について", .ko: "청죽전음전 정보", .fr: "À propos de JadeBamboo"],
        "menu_quit": [.en: "Quit JadeBamboo", .zhHans: "收起退出", .ja: "終了", .ko: "종료", .fr: "Quitter JadeBamboo"],
        "menu_empty": [.en: "No records yet", .zhHans: "尚无传音记录", .ja: "履歴なし", .ko: "기록 없음", .fr: "Aucun enregistrement"],

        // HUD & Live Status
        "hud_listening": [.en: "Listening…", .zhHans: "请说话…", .ja: "話してください…", .ko: "말씀하세요…", .fr: "Parlez…"],
        "hud_badge_listen": [.en: "Voice Array", .zhHans: "传音法阵", .ja: "伝音法陣", .ko: "전음법진", .fr: "Dictée"],
        "hud_badge_locked": [.en: "Hands-Free", .zhHans: "连录传音", .ja: "連続録音", .ko: "연속 녹음", .fr: "Continu"],
        "hud_badge_transcribe": [.en: "Decoding", .zhHans: "凝声成字", .ja: "音声変換", .ko: "음성 변환", .fr: "Décodage"],
        "hud_badge_refine": [.en: "AI Polish", .zhHans: "神识润色", .ja: "神識潤色", .ko: "신식 윤색", .fr: "Affinage"],
        "hud_badge_cmd": [.en: "AI Rewrite", .zhHans: "灵识改写", .ja: "霊識改写", .ko: "영식 개작", .fr: "Réécriture"],
        "hud_badge_done": [.en: "Committed", .zhHans: "落字成章", .ja: "入力完了", .ko: "입력 완료", .fr: "Inséré"],
        "hud_badge_notice": [.en: "Notice", .zhHans: "法阵提示", .ja: "通知", .ko: "알림", .fr: "Info"],
        "hud_badge_guard": [.en: "Protected", .zhHans: "禁制护持", .ja: "保護中", .ko: "보호 중", .fr: "Protégé"],
        "hud_chars_fmt": [.en: "%d chars", .zhHans: "%d字", .ja: "%d文字", .ko: "%d자", .fr: "%d car."],
        "hud_secure_blocked": [.en: "🔒 Password field protected", .zhHans: "🔒 安全输入框已保护，禁止传音", .ja: "🔒 パスワード欄を保護中", .ko: "🔒 비밀번호 입력창 보호됨", .fr: "🔒 Champ mot de passe protégé"],
        "hud_transcribing": [.en: "Transcribing…", .zhHans: "转写中…", .ja: "文字起こし中…", .ko: "변환 중…", .fr: "Transcription…"],
        "hud_refining": [.en: "Refining…", .zhHans: "神识润色中…", .ja: "AI 補正中…", .ko: "AI 교정 중…", .fr: "Affinage…"],
        "hud_locked": [.en: "🔒 Hands-Free · Tap key to finish", .zhHans: "🔒 免按连录 · 再按一次落字", .ja: "🔒 連続録音 · もう一度押して完了", .ko: "🔒 연속 녹음 · 다시 눌러 완료", .fr: "🔒 Continu · Appuyez pour finir"],
        "hud_tab_hint": [.en: "Listening… · Press Tab for AI Rewrite", .zhHans: "聆听中 · 按 Tab 切为指令改写", .ja: "聞き取り中 · Tab で指令モード", .ko: "듣는 중 · Tab으로 명령 모드", .fr: "Écoute · Tab pour réécriture"],
        "hud_cmd_mode": [.en: "✦ Command Mode · Speak instruction", .zhHans: "✦ 灵识指令 · 请说出改写要求", .ja: "✦ 指令モード · 指示を話してください", .ko: "✦ 명령 모드 · 지시어를 말하세요", .fr: "✦ Mode Commande · Dictez"],
        "hud_no_selection": [.en: "No text selected · Continuing dictation", .zhHans: "未选中文字 · 继续普通传音", .ja: "テキスト未選択 · 通常入力を継続", .ko: "선택된 텍스트 없음 · 일반 입력 계속", .fr: "Aucune sélection · Dictée normale"],
        "hud_inserted": [.en: "✓ Inserted", .zhHans: "✓ 已落字", .ja: "✓ 入力完了", .ko: "✓ 입력 완료", .fr: "✓ Inséré"],
        "hud_sent": [.en: "✓ Sent", .zhHans: "✓ 已落字并发送", .ja: "✓ 入力・送信完了", .ko: "✓ 입력 및 전송", .fr: "✓ Envoyé"],
        "hud_copied": [.en: "✓ Copied (⌘V)", .zhHans: "✓ 已存剪贴板 (⌘V)", .ja: "✓ コピー完了 (⌘V)", .ko: "✓ 복사 완료 (⌘V)", .fr: "✓ Copié (⌘V)"],
        "hud_cancelled": [.en: "Cancelled", .zhHans: "已取消", .ja: "キャンセル", .ko: "취소됨", .fr: "Annulé"],

        // Common Buttons & Badges
        "btn_active": [.en: "Active ✓", .zhHans: "启用中 ✓", .ja: "使用中 ✓", .ko: "사용 중 ✓", .fr: "Actif ✓"],
        "btn_activate": [.en: "Activate", .zhHans: "启用", .ja: "有効化", .ko: "활성화", .fr: "Activer"],
        "btn_download": [.en: "Download", .zhHans: "下载", .ja: "ダウンロード", .ko: "다운로드", .fr: "Télécharger"],
        "btn_cancel": [.en: "Cancel", .zhHans: "取消", .ja: "キャンセル", .ko: "취소", .fr: "Annuler"],
        "btn_test": [.en: "Test", .zhHans: "测试连通", .ja: "接続テスト", .ko: "연결 테스트", .fr: "Tester"],
        "btn_save": [.en: "Save", .zhHans: "保存", .ja: "保存", .ko: "저장", .fr: "Enregistrer"],
        "btn_save_activate": [.en: "Save & Activate", .zhHans: "保存并启用", .ja: "保存して有効化", .ko: "저장 및 활성화", .fr: "Enregistrer et activer"],
        "btn_clear": [.en: "Clear", .zhHans: "清空", .ja: "消去", .ko: "지우기", .fr: "Effacer"],
        "btn_refresh": [.en: "Refresh", .zhHans: "刷新", .ja: "更新", .ko: "새로고침", .fr: "Actualiser"],
        "btn_reset": [.en: "Reset", .zhHans: "重置", .ja: "リセット", .ko: "초기화", .fr: "Réinitialiser"],
        "btn_open_settings": [.en: "Grant", .zhHans: "前往授权", .ja: "設定を開く", .ko: "권한 허용", .fr: "Autoriser"],
        "lbl_granted": [.en: "Granted", .zhHans: "已授权", .ja: "許可済み", .ko: "허용됨", .fr: "Accordé"],
        "lbl_provider": [.en: "Provider", .zhHans: "服务商", .ja: "プロバイダ", .ko: "제공자", .fr: "Fournisseur"],
        "lbl_model": [.en: "Model", .zhHans: "模型", .ja: "モデル", .ko: "모델", .fr: "Modèle"],
        "lbl_mirror": [.en: "Mirror", .zhHans: "下载源", .ja: "ミラー", .ko: "미러", .fr: "Miroir"],
        "lbl_base_url": [.en: "URL", .zhHans: "接口地址", .ja: "URL", .ko: "주소", .fr: "URL"],
        "lbl_api_key": [.en: "API Key", .zhHans: "密钥", .ja: "API キー", .ko: "API 키", .fr: "Clé API"],
        "lbl_token": [.en: "Token", .zhHans: "令牌", .ja: "トークン", .ko: "토큰", .fr: "Jeton"],

        // Voice Engine Tab
        "engine_eyebrow": [.en: "SPEECH ENGINE", .zhHans: "传音法阵", .ja: "音声認識", .ko: "음성 인식", .fr: "MOTEUR VOCAL"],
        "engine_title": [.en: "Voice Engine", .zhHans: "语音引擎", .ja: "音声エンジン", .ko: "음성 엔진", .fr: "Moteur Vocal"],
        "engine_sub": [
            .en: "Pick your transcription engine: On-Device, Cloud API, or LAN Local ASR.",
            .zhHans: "三路传音任选其一：本机离线、云端接口或局域网算力节点。",
            .ja: "オンデバイス・クラウド・LAN ローカルから選択。",
            .ko: "온디바이스, 클라우드, LAN 로컬 엔진 중 선택하세요.",
            .fr: "Choisissez : local hors-ligne, API cloud ou serveur LAN."
        ],
        "rec_lang_eyebrow": [.en: "RECOGNITION LANGUAGE", .zhHans: "听音语种", .ja: "認識言語", .ko: "인식 언어", .fr: "LANGUE DE DICTÉE"],
        "lang_auto": [.en: "Auto", .zhHans: "自动识别", .ja: "自動判別", .ko: "자동 감지", .fr: "Auto"],

        "cat_ondevice": [.en: "On-Device", .zhHans: "本机离线", .ja: "オンデバイス", .ko: "온디바이스", .fr: "Local"],
        "cat_ondevice_sub": [.en: "Free · Private", .zhHans: "断网可用 · 免费", .ja: "オフライン無料", .ko: "오프라인 무료", .fr: "Hors-ligne gratuit"],
        "cat_cloud": [.en: "Cloud API", .zhHans: "云端接口", .ja: "クラウド API", .ko: "클라우드 API", .fr: "API Cloud"],
        "cat_cloud_sub": [.en: "Qwen3 · Groq · OpenAI", .zhHans: "千问 · 硅基 · Groq", .ja: "Qwen3・Groq 等", .ko: "Qwen3·Groq 등", .fr: "Qwen3 · Groq · OpenAI"],
        "cat_lan": [.en: "LAN Local ASR", .zhHans: "局域网本地模型", .ja: "LAN ローカル", .ko: "LAN 로컬", .fr: "ASR Réseau Local"],
        "cat_lan_sub": [.en: "Home / Office GPU", .zhHans: "内网算力机", .ja: "ローカル GPU", .ko: "로컬 GPU 노드", .fr: "Serveur GPU local"],

        "local_whisper_title": [.en: "Local Whisper (Metal)", .zhHans: "本地离线 Whisper", .ja: "ローカル Whisper", .ko: "로컬 Whisper", .fr: "Whisper Local"],
        "local_whisper_tag": [.en: "3 Models", .zhHans: "3 款离线模型", .ja: "3 モデル", .ko: "3개 모델", .fr: "3 Modèles"],
        "local_whisper_sub": [
            .en: "Runs locally on Metal GPU. Auto-sleeps after 5 min idle.",
            .zhHans: "本机显卡加速，完全离线；闲置 5 分钟自动休眠省内存。",
            .ja: "Metal GPU で完全オフライン動作。5分無操作で自動休止。",
            .ko: "Metal GPU 완전 오프라인 실행. 5분 유휴 시 자동 절전.",
            .fr: "Accélération Metal hors-ligne. Veille auto après 5 min."
        ],
        "runtime_ready": [.en: "Whisper runtime ready", .zhHans: "本地推理引擎已就绪", .ja: "ランタイム準備完了", .ko: "런타임 준비 완료", .fr: "Moteur prêt"],
        "runtime_missing": [.en: "Whisper runtime required", .zhHans: "需先安装本地推理引擎", .ja: "ランタイムが必要", .ko: "런타임 설치 필요", .fr: "Moteur requis"],
        "runtime_install": [.en: "Install", .zhHans: "一键安装", .ja: "インストール", .ko: "설치", .fr: "Installer"],
        "apple_title": [.en: "Apple Speech", .zhHans: "系统自带语音", .ja: "Apple 音声認識", .ko: "Apple 음성 인식", .fr: "Dictée Apple"],
        "apple_tag": [.en: "Built-in", .zhHans: "免配置", .ja: "内蔵", .ko: "기본 내장", .fr: "Intégré"],
        "apple_sub": [.en: "Zero setup, instant single-language streaming.", .zhHans: "开箱即用，零等待单语实时出字。", .ja: "設定不要、単一言語の即時ストリーミング。", .ko: "설정 불필요, 단일 언어 실시간 입력.", .fr: "Sans configuration, dictée instantanée."],

        "cloud_title": [.en: "Cloud ASR API", .zhHans: "云端多语接口", .ja: "クラウド ASR", .ko: "클라우드 ASR", .fr: "API ASR Cloud"],
        "cloud_sub": [.en: "Fastest multilingual & code-switching accuracy. Key stored in Keychain.", .zhHans: "中英日韩混说最准，密钥存于系统钥匙串。", .ja: "多言語混在に最適。キーはキーチェーン保存。", .ko: "다국어 혼용 최고 정확도. 키체인 암호화 저장.", .fr: "Précision multilingue maximale. Clé dans le Trousseau."],

        "lan_title": [.en: "LAN Local ASR Server", .zhHans: "局域网本地 ASR 模型", .ja: "LAN ローカル ASR", .ko: "LAN 로컬 ASR 서버", .fr: "Serveur ASR Local"],
        "lan_sub": [
            .en: "Connect to a Whisper / FunASR server on your local network.",
            .zhHans: "直连本机或局域网 GPU 机器上的 Whisper / FunASR 服务，免发热、零费用。",
            .ja: "LAN 内の Whisper / FunASR サーバーへ直接接続します。",
            .ko: "사내/가정 LAN의 Whisper / FunASR 서버에 직접 연결합니다.",
            .fr: "Connectez un serveur Whisper / FunASR sur votre réseau local."
        ],
        "scan_lan": [.en: "Scan LAN", .zhHans: "扫描局域网", .ja: "スキャン", .ko: "LAN 스캔", .fr: "Scanner"],
        "scanning_lan": [.en: "Scanning…", .zhHans: "扫描中…", .ja: "スキャン中…", .ko: "스캔 중…", .fr: "Scan…"],

        // AI & Commands Tab
        "ai_eyebrow": [.en: "AI REFINEMENT", .zhHans: "神识润色", .ja: "AI 補正", .ko: "AI 교정", .fr: "AFFINAGE IA"],
        "ai_title": [.en: "AI Refinement & Commands", .zhHans: "神识润色与指令", .ja: "AI 補正と音声コマンド", .ko: "AI 교정 및 명령", .fr: "IA & Commandes"],
        "ai_sub": [
            .en: "Fix ASR typos and strip spoken filler words without altering intent; highlight + Tab to rewrite.",
            .zhHans: "修正同音错字与技术词、自动滤除口语废话；选中文本按 Tab 可语音改写。",
            .ja: "誤認識の修正と口癖・フィラー除去。選択テキストを音声で書き換え可能。",
            .ko: "오인식 교정 및 말버릇·군더더기 제거, 선택 텍스트 음성 수정 지원.",
            .fr: "Corrige l'ASR et retire les tics de langage sans déformer le sens ; sélection + Tab pour réécrire."
        ],
        "ai_toggle_title": [.en: "AI Refinement & Filler Cleanup", .zhHans: "开启神识润色", .ja: "AI 補正・フィラー除去", .ko: "AI 교정 및 군더더기 제거", .fr: "Affinage IA & Nettoyage"],
        "ai_toggle_sub": [.en: "Fixes homophones, tech terms & punctuation, and trims filler words (um, uh, like, 嗯/那个).", .zhHans: "修错字、补标点，并自动去掉口语废话与语气词（嗯、啊、那个、就是说），保留原意。", .ja: "誤字・専門用語を修正し、えー・あの等のフィラーを除去。", .ko: "오타·전문용어 교정 및 음/그/어 같은 군더더기 제거.", .fr: "Corrige les termes techniques et supprime les hésitations orales."],
        "ai_privacy_title": [.en: "Include Local Vocabulary & Accent", .zhHans: "向大模型附带本机词库与口音", .ja: "ローカル語彙・アクセントを送信", .ko: "로컬 어휘·억양 전송", .fr: "Envoyer le vocabulaire local"],
        "ai_privacy_sub": [.en: "Off by default. Enable to send your custom terms and accent hint to your LLM.", .zhHans: "默认关闭；开启后才会随请求发送自定义词库与口音提示。", .ja: "既定オフ。有効時のみ語彙とアクセント情報を送信。", .ko: "기본 꺼짐. 켜면 사용자 어휘와 억양 힌트를 전송합니다.", .fr: "Désactivé par défaut. Inclut votre vocabulaire dans les requêtes LLM."],
        "cmd_title": [.en: "Voice Command Rewrite", .zhHans: "灵识指令 · 选中即改", .ja: "音声コマンド書き換え", .ko: "음성 명령 수정", .fr: "Réécriture Vocale"],
        "cmd_tag": [.en: "✦ Highlight + Tab", .zhHans: "✦ 选中 + Tab", .ja: "✦ 選択 + Tab", .ko: "✦ 선택 + Tab", .fr: "✦ Sélection + Tab"],
        "cmd_step1": [.en: "1. Highlight any text in any app (Chrome, Cursor, WeChat, Mail…).", .zhHans: "① 在任意应用（浏览器、编辑器、微信、文档）中先选中一段文字。", .ja: "① 任意のアプリでテキストを選択します。", .ko: "① 아무 앱에서나 텍스트를 드래그해 선택합니다.", .fr: "① Sélectionnez un texte dans n'importe quelle app."],
        "cmd_step2": [.en: "2. Hold your hotkey, then tap Tab once — the capsule turns purple (✦ Command Mode).", .zhHans: "② 按住传音热键后，顺手轻按一下 Tab — 胶囊变为紫色「✦ 灵识指令」。", .ja: "② キーを長押ししたまま Tab を1回押すと紫色の指令モードになります。", .ko: "② 단축키를 누른 상태에서 Tab을 한 번 누르면 보라색 명령 모드로 전환됩니다.", .fr: "② Maintenez la touche puis appuyez sur Tab — la capsule devient violette."],
        "cmd_step3": [.en: "3. Speak your command (e.g. \"Translate to English\", \"Summarize in 3 bullets\") and release to replace in place.", .zhHans: "③ 说出要求（如「译为英文」「提炼三条要点」「改得更委婉」），松手即原地替换且不自动回车。", .ja: "③ 指示を話して離すと、Enter を押さずにその場で置換されます。", .ko: "③ 지시어를 말하고 손을 떼면 Enter 없이 그 자리에서 바로 교체됩니다.", .fr: "③ Dictez l'instruction et relâchez pour remplacer sur place sans Entrée."],
        "cmd_prereq": [.en: "Requires an AI API Key configured above (works even if daily AI Refinement is toggled off).", .zhHans: "前置：上方填好并保存大模型密钥即可使用（无需开启日常保守纠错）。", .ja: "前提：上で LLM API キーを保存してください（日常補正オフでも利用可）。", .ko: "조건: 위에서 LLM API 키만 저장하면 일상 교정이 꺼져 있어도 작동합니다.", .fr: "Requis : une clé API IA enregistrée ci-dessus (même si l'affinage est désactivé)."],

        // Inbox Tab
        "inbox_eyebrow": [.en: "INBOX & CLIPBOARD", .zhHans: "传音符笺", .ja: "受信箱・履歴", .ko: "인박스·클립보드", .fr: "BOÎTE VOCALE"],
        "inbox_title": [.en: "Transcript Inbox", .zhHans: "传音符笺与剪贴板", .ja: "受信箱", .ko: "인박스", .fr: "Boîte Vocale"],
        "inbox_sub": [.en: "View Raw vs. Final text or restore any previous clipboard entry.", .zhHans: "原文与终版对照留存，历史剪贴板一键还原。", .ja: "原文と確定文の比較、クリップボード履歴の復元。", .ko: "원본·최종본 비교 및 이전 클립보드 원클릭 복원.", .fr: "Comparez brut et final, ou restaurez le presse-papiers."],
        "inbox_seg_tx": [.en: "Transcripts", .zhHans: "转写记录", .ja: "文字起こし", .ko: "받아쓰기", .fr: "Transcriptions"],
        "inbox_seg_clip": [.en: "Clipboard", .zhHans: "剪贴板历史", .ja: "クリップボード", .ko: "클립보드", .fr: "Presse-papiers"],
        "inbox_search_tx": [.en: "Search transcripts…", .zhHans: "检索传音记录…", .ja: "履歴を検索…", .ko: "기록 검색…", .fr: "Rechercher…"],
        "inbox_search_clip": [.en: "Search clipboard…", .zhHans: "检索剪贴板…", .ja: "クリップボード検索…", .ko: "클립보드 검색…", .fr: "Rechercher…"],
        "inbox_empty_tx": [.en: "No dictations yet", .zhHans: "尚无传音记录", .ja: "履歴はまだありません", .ko: "아직 기록이 없습니다", .fr: "Aucune dictée"],
        "inbox_empty_clip": [.en: "No clipboard history yet", .zhHans: "尚无剪贴板记录", .ja: "クリップボード履歴なし", .ko: "클립보드 기록 없음", .fr: "Historique vide"],
        "btn_raw": [.en: "Raw", .zhHans: "原文", .ja: "原文", .ko: "원본", .fr: "Brut"],

        // Preferences Tab
        "prefs_eyebrow": [.en: "PREFERENCES", .zhHans: "洞府御制", .ja: "環境設定", .ko: "환경설정", .fr: "PRÉFÉRENCES"],
        "prefs_title": [.en: "Preferences", .zhHans: "偏好与权限", .ja: "環境設定", .ko: "환경설정", .fr: "Préférences"],
        "prefs_sub": [.en: "Interface language, hotkey, delivery rules, voice profile, and updates.", .zhHans: "界面语言、触发热键、输入习惯、本机声纹与版本更新。", .ja: "表示言語、キー、入力動作、音声プロファイル、更新設定。", .ko: "언어, 단축키, 입력 규칙, 음성 프로필 및 업데이트.", .fr: "Langue, raccourci, profil vocal, autorisations et mises à jour."],
        "seg_trigger": [.en: "General & Trigger", .zhHans: "通用与热键", .ja: "一般とキー", .ko: "일반·단축키", .fr: "Général"],
        "seg_profile": [.en: "Voice Profile", .zhHans: "本机画像", .ja: "音声プロファイル", .ko: "음성 프로필", .fr: "Profil Vocal"],
        "seg_perms": [.en: "Permissions & Updates", .zhHans: "权限与更新", .ja: "権限と更新", .ko: "권한·업데이트", .fr: "Système"],

        "ui_lang_label": [.en: "Interface Language", .zhHans: "界面语言", .ja: "表示言語", .ko: "인터페이스 언어", .fr: "Langue de l'interface"],
        "hotkey_eyebrow": [.en: "PUSH-TO-TALK KEY", .zhHans: "传音热键", .ja: "起動キー", .ko: "단축키", .fr: "TOUCHE DICTÉE"],
        "hotkey_globe": [.en: "Globe", .zhHans: "地球键", .ja: "地球", .ko: "지구본", .fr: "Globe"],
        "hotkey_custom": [.en: "Custom", .zhHans: "自定义", .ja: "カスタム", .ko: "사용자 지정", .fr: "Perso"],
        "hotkey_recording": [.en: "Press Key…", .zhHans: "请按任意键…", .ja: "キーを押す…", .ko: "키 입력…", .fr: "Appuyez…"],
        "hotkey_tip": [
            .en: "Hold to speak · Quick double-tap for hands-free · Tab with selection to rewrite.",
            .zhHans: "长按说话 · 轻快双击免按连录 · 选中文字按 Tab 改写。",
            .ja: "長押しで録音 · 素早く2回押しで連続録音 · 選択中 Tab で改写。",
            .ko: "길게 눌러 말하기 · 빠르게 두 번 눌러 연속 녹음 · 선택 후 Tab 수정.",
            .fr: "Maintenir · Double-clic pour continu · Tab sur sélection pour réécrire."
        ],
        "delivery_eyebrow": [.en: "DELIVERY & PREVIEW", .zhHans: "落字与预览", .ja: "入力とプレビュー", .ko: "입력 및 미리보기", .fr: "INSERTION"],
        "pref_auto_enter_t": [.en: "Auto-Press Enter", .zhHans: "松手自动回车", .ja: "貼り付け後自動 Enter", .ko: "입력 후 자동 Enter", .fr: "Entrée automatique"],
        "pref_auto_enter_s": [.en: "Presses Return automatically after pasting into external fields.", .zhHans: "外部输入框落字后自动发送回车。", .ja: "外部入力欄への貼り付け後に自動で Enter。", .ko: "외부 입력창 붙여넣기 후 자동으로 Enter 전송.", .fr: "Appuie sur Entrée après collage externe."],
        "pref_smart_app_t": [.en: "Smart Per-App Safety", .zhHans: "按应用防误发", .ja: "アプリ別安全制御", .ko: "앱별 자동 안전 제어", .fr: "Sécurité par app"],
        "pref_smart_app_s": [.en: "Skips Auto-Enter in Terminals, IDEs, and Docs; keeps instant send in Chat apps.", .zhHans: "终端、代码编辑器与文档自动关闭回车，聊天软件照常秒发。", .ja: "ターミナル・IDE・文書では自動 Enter を抑止。", .ko: "터미널·IDE·문서에서는 자동 Enter 차단, 채팅 앱만 즉시 전송.", .fr: "Désactive Entrée dans Terminal, IDE et éditeurs."],
        "pref_punct_t": [.en: "Smart Punctuation", .zhHans: "智能标点", .ja: "スマート句読点", .ko: "스마트 문장부호", .fr: "Ponctuation intelligente"],
        "pref_punct_s": [.en: "Adds natural punctuation when AI refinement is off (skipped in Terminals & IDEs).", .zhHans: "关闭神识润色时自动补全句末与停顿标点（终端与代码编辑器自动跳过）。", .ja: "AI 補正オフ時に自然な句読点を自動付与（ターミナル・IDE では除外）。", .ko: "AI 교정이 꺼져 있을 때 자연스러운 문장부호를 자동 추가(터미널·IDE 제외).", .fr: "Ajoute une ponctuation naturelle hors IA (ignoré dans Terminal/IDE)."],
        "pref_clip_t": [.en: "Capture System Clipboard History", .zhHans: "记录系统剪贴板历史", .ja: "システムクリップボードを記録", .ko: "시스템 클립보드 기록", .fr: "Historique du presse-papiers"],
        "pref_clip_s": [.en: "Saves prior non-concealed clipboard text before pasting (password managers are always skipped).", .zhHans: "粘贴前自动留存原有剪贴板文本至传音笺（密码管理器隐私内容始终跳过）。", .ja: "貼り付け前のクリップボード履歴を保存（パスワード管理アプリは除外）。", .ko: "붙여넣기 전 기존 클립보드 텍스트를 보관합니다(비밀번호 관리자 항목 제외).", .fr: "Enregistre le presse-papiers avant collage (mots de passe toujours ignorés)."],
        "pref_preview_t": [.en: "Dual-Stage Live Preview", .zhHans: "双阶段实时预览", .ja: "リアルタイム仮表示", .ko: "2단계 실시간 미리보기", .fr: "Aperçu en direct"],
        "pref_preview_s": [.en: "Shows live draft text while recording, then commits the final transcript.", .zhHans: "说话时胶囊实时出字，松手换高精度终稿。", .ja: "録音中に仮テキストを表示し、終了時に確定文を反映。", .ko: "녹음 중 임시 자막 표시 후 완료 시 고정밀 최종본 반영.", .fr: "Affiche un brouillon en direct avant le texte final."],
        "pref_sound_t": [.en: "Subtle Sound Cues", .zhHans: "轻音提示", .ja: "操作音", .ko: "효과음", .fr: "Sons discrets"],
        "pref_sound_s": [.en: "Plays a soft tick on start and completion.", .zhHans: "启录与落字时轻响一声。", .ja: "開始と完了時に控えめな音を鳴らします。", .ko: "시작 및 완료 시 부드러운 알림음 재생.", .fr: "Son discret au début et à la fin."],

        "profile_eyebrow": [.en: "100% ON-DEVICE PROFILE", .zhHans: "本机专属记忆（绝不上传）", .ja: "ローカル音声プロファイル", .ko: "100% 로컬 음성 프로필", .fr: "PROFIL 100 % LOCAL"],
        "vocab_label": [.en: "Custom Vocabulary (comma-separated)", .zhHans: "常用词库（逗号分隔）", .ja: "カスタム語彙（カンマ区切り）", .ko: "사용자 어휘 (쉼표 구분)", .fr: "Vocabulaire personnalisé"],
        "accent_label": [.en: "Accent / Dialect", .zhHans: "口音偏好", .ja: "アクセント", .ko: "억양 / 방언", .fr: "Accent"],
        "vp_title": [.en: "Speaker Voiceprint Filter", .zhHans: "本机声纹过滤旁人语音", .ja: "話者声紋フィルタ", .ko: "화자 성문 필터", .fr: "Filtre d'empreinte vocale"],
        "vp_sub": [.en: "Learns your voice locally after 3 dictations and drops background speakers.", .zhHans: "说满 3 次自动记下你的声纹，过滤背景旁人插话。", .ja: "3回の発話で声紋を学習し、周囲の割り込みを除外。", .ko: "3회 발화 후 성문을 학습해 주변 타인 음성을 제외합니다.", .fr: "Apprend votre voix en 3 dictées et écarte les voix parasites."],

        "perms_eyebrow": [.en: "MACOS PERMISSIONS", .zhHans: "系统权限", .ja: "システム権限", .ko: "시스템 권한", .fr: "AUTORISATIONS"],
        "perm_ax_t": [.en: "Accessibility", .zhHans: "辅助功能", .ja: "アクセシビリティ", .ko: "손쉬운 사용", .fr: "Accessibilité"],
        "perm_ax_s": [.en: "Global hotkey, paste, and selection reading.", .zhHans: "全局热键、粘贴落字与选区读取必需。", .ja: "ホットキー、貼り付け、選択取得に必須。", .ko: "전역 단축키, 붙여넣기 및 선택 읽기에 필수.", .fr: "Raccourci global, collage et lecture de sélection."],
        "perm_mic_t": [.en: "Microphone", .zhHans: "麦克风", .ja: "マイク", .ko: "마이크", .fr: "Microphone"],
        "perm_mic_s": [.en: "Capture your voice while holding the key.", .zhHans: "按住热键时采集人声。", .ja: "キー長押し中の音声収録に必須。", .ko: "단축키를 누르는 동안 음성 수집.", .fr: "Capture votre voix pendant la dictée."],
        "perm_sr_t": [.en: "Speech Recognition", .zhHans: "语音识别", .ja: "音声認識", .ko: "음성 인식", .fr: "Reconnaissance vocale"],
        "perm_sr_s": [.en: "Used for Apple Speech & Live Preview.", .zhHans: "系统语音引擎与双阶段实时预览使用。", .ja: "Apple 音声認識とライブ仮表示に使用。", .ko: "Apple 음성 인식 및 실시간 미리보기용.", .fr: "Pour Dictée Apple et aperçu en direct."],

        "check_updates_btn": [.en: "Check for Updates", .zhHans: "检查更新", .ja: "アップデート確認", .ko: "업데이트 확인", .fr: "Vérifier"],
        "checking_updates": [.en: "Checking GitHub…", .zhHans: "查探新版中…", .ja: "確認中…", .ko: "확인 중…", .fr: "Vérification…"],
        "up_to_date": [.en: "Up to date", .zhHans: "已是最新版本", .ja: "最新です", .ko: "최신 버전입니다", .fr: "À jour"],
        "open_release": [.en: "Download Update", .zhHans: "下载新版", .ja: "ダウンロード", .ko: "업데이트 다운로드", .fr: "Télécharger"],
        "btn_later": [.en: "Later", .zhHans: "稍后", .ja: "あとで", .ko: "나중에", .fr: "Plus tard"],
        "update_failed": [.en: "Unable to reach GitHub right now", .zhHans: "暂无法连接 GitHub，请稍后再试", .ja: "GitHub に接続できません", .ko: "GitHub에 연결할 수 없습니다", .fr: "Impossible de joindre GitHub"],
        "update_avail_title": [.en: "New Version Available", .zhHans: "发现新版本", .ja: "新しいバージョンがあります", .ko: "새 버전이 있습니다", .fr: "Nouvelle version disponible"],
        "update_sub": [.en: "Check GitHub Releases for new versions.", .zhHans: "从 GitHub Releases 检查最新安装包。", .ja: "GitHub Releases から最新版を確認。", .ko: "GitHub Releases에서 최신 버전을 확인합니다.", .fr: "Vérifier les nouvelles versions sur GitHub."]
    ]
}
