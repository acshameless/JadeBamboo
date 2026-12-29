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

/// Centralized, concise, zero-mixed-language UI string catalog across all 5 languages.
/// Chinese copy adopts a crisp, refined "青竹小轩 / 凡人修仙传" sensibility — concise and instantly clear.
public enum L10n {
    public static var current: AppUILanguage { AppSettings.shared.uiLanguage }

    public static var allKeys: Set<String> { Set(table.keys) }

    public static func rawEntry(for key: String) -> [AppUILanguage: String]? {
        table[key]
    }

    public static func t(_ key: String, lang: AppUILanguage? = nil) -> String {
        let l = lang ?? current
        if let value = table[key]?[l] {
            return value
        }
        #if DEBUG
        assertionFailure("Missing L10n translation for key '\(key)' in language '\(l.rawValue)'")
        #endif
        return table[key]?[.en] ?? key
    }

    private static let table: [String: [AppUILanguage: String]] = [
        // Brand & Sidebar
        "brand_name": [.en: "Voice", .zhHans: "传音符箓", .ja: "伝音符籙", .ko: "전음부록", .fr: "Voice"],
        "brand_sub": [.en: "FIVE-PILLAR VOICE", .zhHans: "五柱音律 · 念起成章", .ja: "Voice · 五柱音律", .ko: "Voice · 오주음률", .fr: "VOIX · CINQ PILIERS"],
        "tab_engine": [.en: "Voice Engine", .zhHans: "传音法阵", .ja: "音声エンジン", .ko: "음성 엔진", .fr: "Moteur vocal"],
        "tab_ai": [.en: "AI & Commands", .zhHans: "神识润色", .ja: "AI 補正・指令", .ko: "AI 교정·명령", .fr: "IA & commandes"],
        "tab_inbox": [.en: "Inbox", .zhHans: "传音符笺", .ja: "受信箱", .ko: "인박스", .fr: "Boîte vocale"],
        "tab_prefs": [.en: "Preferences", .zhHans: "洞府御制", .ja: "環境設定", .ko: "환경설정", .fr: "Préférences"],
        "sidebar_ai_on": [.en: "AI On", .zhHans: "神识开启", .ja: "AI オン", .ko: "AI 켜짐", .fr: "IA active"],
        "sidebar_direct": [.en: "Direct", .zhHans: "直出", .ja: "直接入力", .ko: "직접 입력", .fr: "Direct"],
        "settings_window_title": [.en: "Voice Settings", .zhHans: "传音符箓 · 洞府御制", .ja: "伝音符籙 設定", .ko: "전음부록 설정", .fr: "Réglages Voice"],
        "sidebar_search": [.en: "Find setting…", .zhHans: "查找设置…", .ja: "設定を検索…", .ko: "설정 검색…", .fr: "Chercher un réglage…"],

        // Localized Engine Badges
        "eng_whisper": [.en: "Whisper", .zhHans: "离线 Whisper", .ja: "ローカル Whisper", .ko: "로컬 Whisper", .fr: "Whisper local"],
        "eng_local_qwen3": [.en: "Qwen3 MLX", .zhHans: "离线千问 MLX", .ja: "Qwen3 MLX", .ko: "Qwen3 MLX", .fr: "Qwen3 MLX"],
        "qwen3_local_title": [.en: "Local Qwen3-ASR (Apple Silicon MLX)", .zhHans: "本机千问 Qwen3-ASR（Apple Silicon 本地引擎）", .ja: "ローカル Qwen3-ASR (MLX)", .ko: "로컬 Qwen3-ASR (MLX)", .fr: "Qwen3-ASR local (MLX)"],
        "qwen3_local_sub": [.en: "Top-ranked Chinese, 22 dialects & mixed-language accuracy on Apple Silicon (~400 MB 4-bit, one-click isolated setup).", .zhHans: "中文、22 种方言与中英混说榜首；Apple Silicon 本机离线推理，4-bit 约 400 MB，一键隔离安装。", .ja: "Apple Silicon で動作する高精度多言語エンジン（~400 MB、ワンクリック導入）。", .ko: "Apple Silicon 고정밀 다국어 로컬 엔진 (~400 MB, 원클릭 설치).", .fr: "Précision multilingue sur Apple Silicon (~400 Mo 4-bit, installation en un clic)."],
        "qwen3_local_install": [.en: "One-Click Setup", .zhHans: "一键内置安装", .ja: "ワンクリック導入", .ko: "원클릭 설치", .fr: "Installer"],
        "qwen3_local_installing": [.en: "Installing…", .zhHans: "安装中…", .ja: "導入中…", .ko: "설치 중…", .fr: "Installation…"],
        "eng_apple": [.en: "Apple Speech", .zhHans: "系统语音", .ja: "Apple 音声", .ko: "Apple 음성", .fr: "Dictée Apple"],
        "eng_qwen": [.en: "Qwen3-ASR", .zhHans: "千问 ASR", .ja: "Qwen3-ASR", .ko: "Qwen3-ASR", .fr: "Qwen3-ASR"],
        "eng_sensevoice": [.en: "SenseVoice", .zhHans: "SenseVoice", .ja: "SenseVoice", .ko: "SenseVoice", .fr: "SenseVoice"],
        "eng_groq": [.en: "Groq", .zhHans: "Groq", .ja: "Groq", .ko: "Groq", .fr: "Groq"],
        "eng_lan": [.en: "LAN ASR", .zhHans: "局域网模型", .ja: "LAN モデル", .ko: "LAN 모델", .fr: "ASR LAN"],
        "eng_cloud": [.en: "Cloud ASR", .zhHans: "云端接口", .ja: "クラウド ASR", .ko: "클라우드 ASR", .fr: "ASR Cloud"],
        "model_desc_turbo": [.en: "Recommended · Best speed & accuracy balance (ZH / EN / JA / KO / FR)", .zhHans: "推荐 · 速度与精准兼得（中/英/日/韩/法）", .ja: "推奨 · 速度と精度のバランス最適（多言語）", .ko: "추천 · 속도와 정확도의 균형 (다국어)", .fr: "Recommandé · Meilleur équilibre vitesse et précision"],
        "model_desc_small": [.en: "Ultra-Fast & Lightweight · Low RAM footprint for older Macs", .zhHans: "轻巧极速 · 内存占用低，老机型流畅", .ja: "超軽量・高速 · メモリ消費が少なく旧機種でも快適", .ko: "초경량·고속 · 낮은 메모리 사용량", .fr: "Ultra-rapide et léger · Faible consommation mémoire"],
        "model_desc_large": [.en: "Maximum Multilingual Accuracy · Best for heavy accents & complex terms", .zhHans: "最高精度 · 重口音与复杂术语表现最佳", .ja: "最高精度 · 強い訛りや専門用語に最適", .ko: "최고 정확도 · 강한 억양 및 전문 용어에 최적", .fr: "Précision maximale · Idéal pour accents et termes complexes"],

        // Localized Recognition & Target Languages
        "rec_lang_zh": [.en: "Chinese (Simplified)", .zhHans: "简体中文", .ja: "中国語（簡体）", .ko: "중국어(간체)", .fr: "Chinois (simplifié)"],
        "rec_lang_zh_tw": [.en: "Chinese (Traditional)", .zhHans: "繁體中文", .ja: "中国語（繁体）", .ko: "중국어(번체)", .fr: "Chinois (traditionnel)"],
        "rec_lang_en": [.en: "English", .zhHans: "英文", .ja: "英語", .ko: "영어", .fr: "Anglais"],
        "rec_lang_ja": [.en: "Japanese", .zhHans: "日语", .ja: "日本語", .ko: "일본어", .fr: "Japonais"],
        "rec_lang_ko": [.en: "Korean", .zhHans: "韩语", .ja: "韓国語", .ko: "한국어", .fr: "Coréen"],
        "rec_lang_fr": [.en: "French", .zhHans: "法语", .ja: "フランス語", .ko: "프랑스어", .fr: "Français"],
        "target_lang_eyebrow": [.en: "TARGET OUTPUT LANGUAGE", .zhHans: "目标输出语言（自动转译）", .ja: "出力言語（自動翻訳）", .ko: "목표 출력 언어 (자동 번역)", .fr: "LANGUE DE SORTIE (TRADUCTION)"],
        "target_lang_same": [.en: "Same as Spoken", .zhHans: "跟随原语", .ja: "話した言語のまま", .ko: "말한 언어 그대로", .fr: "Langue parlée"],
        "target_lang_need_llm": [.en: "Configure an AI API key in AI & Commands to enable auto-translation.", .zhHans: "需先在「神识润色」中配置大模型 API Key 方可自动转译。", .ja: "自動翻訳には AI 補正タブで API キーを設定してください。", .ko: "자동 번역을 사용하려면 AI 교정 탭에서 API 키를 설정하세요.", .fr: "Configurez une clé API dans IA & commandes pour traduire."],
        "target_lang_go_llm": [.en: "Configure AI →", .zhHans: "前往配置 →", .ja: "設定へ →", .ko: "설정하기 →", .fr: "Configurer →"],

        // Permission Warnings (Menu Bar & Alerts)
        "perm_ax_needed": [.en: "Accessibility Permission Needed", .zhHans: "需授予辅助功能权限", .ja: "アクセシビリティ権限が必要です", .ko: "손쉬운 사용 권한이 필요합니다", .fr: "Autorisation d'accessibilité requise"],
        "perm_ax_grant": [.en: "Grant Accessibility Permission…", .zhHans: "前往授予辅助功能权限…", .ja: "アクセシビリティを許可…", .ko: "손쉬운 사용 권한 허용…", .fr: "Accorder l'accessibilité…"],
        "perm_tap_inactive": [.en: "Hotkey Monitor Inactive — Check Accessibility", .zhHans: "热键监听未就绪 · 请检查辅助功能", .ja: "キー監視停止中 · 権限を確認", .ko: "단축키 감지 비활성 · 권한 확인", .fr: "Raccourci inactif · Vérifier l'accessibilité"],
        "perm_mic_needed": [.en: "Microphone Permission Needed", .zhHans: "需授予麦克风权限", .ja: "マイク権限が必要です", .ko: "마이크 권한이 필요합니다", .fr: "Autorisation micro requise"],
        "perm_mic_grant": [.en: "Grant Microphone Permission…", .zhHans: "前往授予麦克风权限…", .ja: "マイクを許可…", .ko: "마이크 권한 허용…", .fr: "Accorder le micro…"],
        "perm_sr_needed": [.en: "Speech Recognition Permission Needed", .zhHans: "需授予语音识别权限", .ja: "音声認識権限が必要です", .ko: "음성 인식 권한이 필요합니다", .fr: "Autorisation dictée requise"],
        "perm_sr_grant": [.en: "Grant Speech Recognition Permission…", .zhHans: "前往授予语音识别权限…", .ja: "音声認識を許可…", .ko: "음성 인식 권한 허용…", .fr: "Accorder la dictée…"],
        "perm_mic_denied": [.en: "Microphone permission denied", .zhHans: "麦克风权限被拒绝", .ja: "マイク権限が拒否されています", .ko: "마이크 권한이 거부되었습니다", .fr: "Autorisation du micro refusée"],
        "perm_sr_denied": [.en: "Speech Recognition permission denied", .zhHans: "语音识别权限被拒绝", .ja: "音声認識権限が拒否されています", .ko: "음성 인식 권한이 거부되었습니다", .fr: "Autorisation de dictée refusée"],

        // Draft Pad
        "draft_hint": [.en: "Edit, delete, or press ⌘V to paste", .zhHans: "可直接编辑、删去，或 ⌘V 粘贴", .ja: "編集・削除または ⌘V で貼り付け", .ko: "편집·삭제 또는 ⌘V로 붙여넣기", .fr: "Éditer, supprimer ou ⌘V pour coller"],
        "draft_delete": [.en: "Delete", .zhHans: "删去", .ja: "削除", .ko: "삭제", .fr: "Supprimer"],
        "draft_copy": [.en: "Copy", .zhHans: "复制", .ja: "コピー", .ko: "복사", .fr: "Copier"],
        "draft_copied": [.en: "Copied", .zhHans: "已复制", .ja: "コピー済み", .ko: "복사됨", .fr: "Copié"],

        // Menu Bar
        "menu_hold": [.en: "Hold", .zhHans: "按住", .ja: "長押し", .ko: "길게 누름", .fr: "Maintenir"],
        "menu_start_dictation": [.en: "Start Dictation", .zhHans: "开始传音", .ja: "録音を開始", .ko: "받아쓰기 시작", .fr: "Démarrer la dictée"],
        "menu_stop_dictation": [.en: "Finish Dictation", .zhHans: "结束并落字", .ja: "録音を完了", .ko: "받아쓰기 완료", .fr: "Terminer la dictée"],
        "menu_cancel_dictation": [.en: "Cancel Dictation", .zhHans: "取消当前传音", .ja: "録音をキャンセル", .ko: "받아쓰기 취소", .fr: "Annuler la dictée"],
        "menu_rec_lang": [.en: "Recognition Language", .zhHans: "听音语种", .ja: "認識言語", .ko: "인식 언어", .fr: "Langue de dictée"],
        "menu_target_lang": [.en: "Output Language", .zhHans: "目标输出语言", .ja: "出力言語", .ko: "출력 언어", .fr: "Langue de sortie"],
        "menu_ai_refine": [.en: "AI Refinement", .zhHans: "神识润色", .ja: "AI 補正", .ko: "AI 교정", .fr: "Affinage IA"],
        "menu_inbox": [.en: "Inbox & Clipboard", .zhHans: "传音符笺（点即复制）", .ja: "履歴・クリップボード", .ko: "기록·클립보드", .fr: "Historique & copie"],
        "menu_clipboard_header": [.en: "Clipboard History", .zhHans: "── 剪贴板旧录（点即还原）──", .ja: "── クリップボード履歴 ──", .ko: "── 클립보드 기록 ──", .fr: "── Presse-papiers ──"],
        "menu_open_inbox": [.en: "Open Full Inbox…", .zhHans: "展开完整传音符笺…", .ja: "すべての履歴を開く…", .ko: "전체 기록 열기…", .fr: "Ouvrir tout…"],
        "menu_settings": [.en: "Settings…", .zhHans: "洞府御制…", .ja: "設定…", .ko: "설정…", .fr: "Réglages…"],
        "menu_check_updates": [.en: "Check for Updates…", .zhHans: "查探新版…", .ja: "アップデート確認…", .ko: "업데이트 확인…", .fr: "Mises à jour…"],
        "menu_about": [.en: "About Voice", .zhHans: "关于传音符箓", .ja: "伝音符籙について", .ko: "전음부록 정보", .fr: "À propos de Voice"],
        "menu_quit": [.en: "Quit Voice", .zhHans: "收起退出", .ja: "終了", .ko: "종료", .fr: "Quitter Voice"],
        "menu_empty": [.en: "No records yet", .zhHans: "尚无传音记录", .ja: "履歴なし", .ko: "기록 없음", .fr: "Aucun enregistrement"],
        "menu_copied_recent": [.en: "Copied to clipboard", .zhHans: "已复制到剪贴板", .ja: "クリップボードにコピーしました", .ko: "클립보드에 복사했습니다", .fr: "Copié dans le presse-papiers"],
        "a11y_menubar_idle": [.en: "Voice Ready", .zhHans: "传音符箓就绪", .ja: "伝音符籙 待機中", .ko: "전음부록 대기 중", .fr: "Voice prêt"],
        "a11y_menubar_recording": [.en: "Recording", .zhHans: "传音聆听中", .ja: "録音中", .ko: "녹음 중", .fr: "Enregistrement"],
        "a11y_menubar_refining": [.en: "Refining", .zhHans: "神识润色中", .ja: "AI 補正中", .ko: "AI 교정 중", .fr: "Affinage"],
        "a11y_menubar_permission": [.en: "Permission Required", .zhHans: "需要系统权限", .ja: "権限が必要", .ko: "권한 필요", .fr: "Autorisation requise"],

        // HUD & Live Status
        "hud_a11y_label": [.en: "Voice Dictation Status", .zhHans: "传音符箓听写状态", .ja: "伝音符籙 音声入力ステータス", .ko: "전음부록 받아쓰기 상태", .fr: "Statut de dictée Voice"],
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
        "hud_secure_blocked": [.en: "Password field protected", .zhHans: "安全输入框已保护，禁止传音", .ja: "パスワード欄を保護中", .ko: "비밀번호 입력창 보호됨", .fr: "Champ mot de passe protégé"],
        "hud_transcribing": [.en: "Transcribing…", .zhHans: "转写中…", .ja: "文字起こし中…", .ko: "변환 중…", .fr: "Transcription…"],
        "hud_refining": [.en: "Refining…", .zhHans: "神识润色中…", .ja: "AI 補正中…", .ko: "AI 교정 중…", .fr: "Affinage…"],
        "hud_locked": [.en: "Hands-Free · Tap key to finish", .zhHans: "免按连录 · 再按一次落字", .ja: "連続録音 · もう一度押して完了", .ko: "연속 녹음 · 다시 눌러 완료", .fr: "Continu · Appuyez pour finir"],
        "hud_tab_hint": [.en: "Listening… · Press Tab for AI Rewrite", .zhHans: "聆听中 · 按 Tab 切为指令改写", .ja: "聞き取り中 · Tab で指令モード", .ko: "듣는 중 · Tab으로 명령 모드", .fr: "Écoute · Tab pour réécriture"],
        "hud_cmd_mode": [.en: "Command Mode · Speak instruction", .zhHans: "灵识指令 · 请说出改写要求", .ja: "指令モード · 指示を話してください", .ko: "명령 모드 · 지시어를 말하세요", .fr: "Mode commande · Dictez"],
        "hud_no_selection": [.en: "No text selected · Continuing dictation", .zhHans: "未选中文字 · 继续普通传音", .ja: "テキスト未選択 · 通常入力を継続", .ko: "선택된 텍스트 없음 · 일반 입력 계속", .fr: "Aucune sélection · Dictée normale"],
        "hud_inserted": [.en: "Inserted", .zhHans: "已落字", .ja: "入力完了", .ko: "입력 완료", .fr: "Inséré"],
        "hud_sent": [.en: "Sent", .zhHans: "已落字并发送", .ja: "入力・送信完了", .ko: "입력 및 전송", .fr: "Envoyé"],
        "hud_copied": [.en: "Copied (⌘V)", .zhHans: "已存剪贴板 (⌘V)", .ja: "コピー完了 (⌘V)", .ko: "복사 완료 (⌘V)", .fr: "Copié (⌘V)"],
        "hud_cancelled": [.en: "Cancelled", .zhHans: "已取消", .ja: "キャンセル", .ko: "취소됨", .fr: "Annulé"],

        // Session Status & Notices (Zero Hardcoded Strings)
        "status_speech_error_fmt": [.en: "Speech error: %@", .zhHans: "语音识别出错：%@", .ja: "音声認識エラー：%@", .ko: "음성 인식 오류: %@", .fr: "Erreur vocale : %@"],
        "hud_speech_error": [.en: "Speech error", .zhHans: "语音识别出错", .ja: "音声認識エラー", .ko: "음성 인식 오류", .fr: "Erreur vocale"],
        "status_no_target_app": [.en: "No focused target app detected", .zhHans: "未检测到当前聚焦的应用窗口", .ja: "対象アプリが見つかりません", .ko: "대상 앱 창을 찾을 수 없습니다", .fr: "Aucune fenêtre active détectée"],
        "hud_no_target_app": [.en: "No target app", .zhHans: "未检测到目标窗口", .ja: "対象ウィンドウなし", .ko: "대상 창 없음", .fr: "Aucune fenêtre"],
        "status_session_timeout": [.en: "Dictation timed out and was reset", .zhHans: "本次传音超时，已自动重置", .ja: "タイムアウトによりリセットされました", .ko: "시간 초과로 초기화되었습니다", .fr: "Délai dépassé, session réinitialisée"],
        "hud_session_timeout": [.en: "Timed out", .zhHans: "传音超时", .ja: "タイムアウト", .ko: "시간 초과", .fr: "Délai dépassé"],
        "status_mic_silent": [.en: "No microphone input detected — check System Settings → Sound", .zhHans: "未检测到麦克风信号，请检查系统设置 → 声音输入设备", .ja: "マイク入力が検出されません（システム設定 → サウンドを確認）", .ko: "마이크 입력이 감지되지 않습니다(시스템 설정 → 사운드 확인)", .fr: "Aucun signal micro détecté — vérifiez Réglages Système → Son"],
        "hud_mic_silent": [.en: "Mic silent — check input", .zhHans: "麦克风无声 · 请查输入源", .ja: "マイク無音 · 入力確認", .ko: "마이크 무음 · 입력 확인", .fr: "Micro muet · Vérifiez"],
        "status_cmd_need_llm": [.en: "Configure an AI API key in AI & Commands to use Voice Command Mode", .zhHans: "灵识指令需先在「神识润色」中配置大模型 API", .ja: "音声コマンドには AI 補正タブで API キーの設定が必要です", .ko: "음성 명령을 사용하려면 AI 교정 탭에서 API 키를 설정하세요", .fr: "Configurez une clé API IA dans IA & commandes pour le mode commande"],
        "hud_cmd_need_llm": [.en: "Configure AI API first", .zhHans: "请先配置神识大模型 API", .ja: "AI API を設定してください", .ko: "AI API를 먼저 설정하세요", .fr: "Configurez l'API IA d'abord"],
        "status_cmd_failed_fmt": [.en: "Voice command failed: %@", .zhHans: "灵识指令执行失败：%@", .ja: "音声コマンド失敗：%@", .ko: "음성 명령 실패: %@", .fr: "Commande vocale échouée : %@"],
        "hud_cmd_failed": [.en: "Command failed", .zhHans: "指令执行失败", .ja: "コマンド失敗", .ko: "명령 실행 실패", .fr: "Commande échouée"],
        "status_llm_fallback": [.en: "AI refinement unavailable — used raw transcript", .zhHans: "神识润色未连通，已落字原始转写", .ja: "AI 補正失敗のため原文を使用しました", .ko: "AI 교정 실패로 원본 텍스트를 입력했습니다", .fr: "Affinage IA indisponible — texte brut utilisé"],
        "status_focus_saved": [.en: "Window switched — saved to Inbox & copied", .zhHans: "窗口已切换，已存传音符笺并复制", .ja: "ウィンドウ切替を検知 — 履歴に保存・コピー済み", .ko: "창 전환 감지 — 기록 저장 및 복사 완료", .fr: "Fenêtre changée — enregistré et copié"],
        "hud_focus_saved": [.en: "Saved & copied (⌘V)", .zhHans: "已存符笺并复制 (⌘V)", .ja: "保存・コピー済み (⌘V)", .ko: "저장 및 복사됨 (⌘V)", .fr: "Enregistré et copié (⌘V)"],
        "hint_focus_saved": [.en: "Window switched — saved & copied", .zhHans: "窗口已切换，已存传音符笺并复制", .ja: "ウィンドウ切替のため保存・コピー", .ko: "창 전환으로 저장 및 복사됨", .fr: "Fenêtre changée, enregistré et copié"],
        "hint_partial_salvaged": [.en: "Partial transcript saved before error", .zhHans: "出错前已抢救留存部分转写内容", .ja: "エラー前の途中結果を保存しました", .ko: "오류 전 부분 받아쓰기를 보관했습니다", .fr: "Transcription partielle sauvegardée"],
        "status_copied_clipboard": [.en: "Copied to clipboard (⌘V to paste)", .zhHans: "已复制到剪贴板（⌘V 粘贴）", .ja: "クリップボードにコピーしました (⌘V)", .ko: "클립보드에 복사했습니다 (⌘V)", .fr: "Copié dans le presse-papiers (⌘V)"],
        "hud_copied_clipboard": [.en: "Copied (⌘V)", .zhHans: "已复制到剪贴板 (⌘V)", .ja: "コピー済み (⌘V)", .ko: "복사됨 (⌘V)", .fr: "Copié (⌘V)"],
        "hint_copied_no_enter": [.en: "Copied to clipboard (no Auto-Enter)", .zhHans: "已复制到剪贴板，未自动回车", .ja: "クリップボードへコピー（自動 Enter なし）", .ko: "클립보드에 복사됨 (자동 Enter 없음)", .fr: "Copié sans Entrée automatique"],
        "hint_sent_clip_kept": [.en: "Auto-Enter sent · previous clipboard preserved", .zhHans: "已自动回车 · 原剪贴板已保留", .ja: "自動送信済み · 元のクリップボード保持", .ko: "자동 전송됨 · 기존 클립보드 유지", .fr: "Envoyé · presse-papiers préservé"],
        "hint_sent_clip_unrestored": [.en: "Auto-Enter sent · transcript kept in clipboard", .zhHans: "已自动回车 · 本次文本留存于剪贴板", .ja: "自動送信済み · 結果をクリップボードに保持", .ko: "자동 전송됨 · 클립보드에 보관됨", .fr: "Envoyé · texte conservé dans le presse-papiers"],
        "hint_safe_no_enter": [.en: "Inserted · Auto-Enter skipped for Terminal/IDE/Docs", .zhHans: "已落字 · 终端/编辑器/文档防误发回车", .ja: "入力完了 · ターミナル/IDE のため自動 Enter 抑止", .ko: "입력 완료 · 터미널/IDE 자동 Enter 차단", .fr: "Inséré · Entrée ignorée dans Terminal/IDE"],
        "hint_inserted_clip_kept": [.en: "Inserted · previous clipboard preserved", .zhHans: "已落字 · 原剪贴板已保留", .ja: "入力完了 · 元のクリップボード保持", .ko: "입력 완료 · 기존 클립보드 유지", .fr: "Inséré · presse-papiers préservé"],
        "hint_inserted_clip_unrestored": [.en: "Inserted · transcript kept in clipboard", .zhHans: "已落字 · 本次文本留存于剪贴板", .ja: "入力完了 · 結果をクリップボードに保持", .ko: "입력 완료 · 클립보드에 보관됨", .fr: "Inséré · texte conservé dans le presse-papiers"],
        "status_cjk_switch_failed": [.en: "Input source switch failed — saved to Inbox & copied", .zhHans: "切换输入法失败，已存传音符笺并复制", .ja: "入力ソース切替失敗 — 履歴保存・コピー済み", .ko: "입력기 전환 실패 — 저장 및 복사됨", .fr: "Échec changement clavier — enregistré et copié"],
        "hud_cjk_switch_failed": [.en: "IME switch failed · Copied", .zhHans: "输入法切换失败 · 已复制", .ja: "IME 切替失敗 · コピー済み", .ko: "입력기 전환 실패 · 복사됨", .fr: "Échec clavier · Copié"],
        "status_clipboard_failed": [.en: "Clipboard write failed — saved to Inbox", .zhHans: "剪贴板写入失败，已存传音符笺", .ja: "クリップボード書込失敗 — 履歴に保存済み", .ko: "클립보드 쓰기 실패 — 기록에 저장됨", .fr: "Échec presse-papiers — enregistré"],
        "hud_clipboard_failed": [.en: "Clipboard failed · Saved", .zhHans: "剪贴板异常 · 已存符笺", .ja: "書込失敗 · 履歴保存", .ko: "클립보드 실패 · 저장됨", .fr: "Échec copie · Enregistré"],
        "status_paste_event_failed": [.en: "Paste shortcut failed — saved to Inbox & copied", .zhHans: "模拟粘贴失败，已存传音符笺并复制", .ja: "貼り付け送信失敗 — 履歴保存・コピー済み", .ko: "붙여넣기 전송 실패 — 저장 및 복사됨", .fr: "Échec collage — enregistré et copié"],
        "hud_paste_event_failed": [.en: "Paste failed · Copied", .zhHans: "粘贴失败 · 已复制", .ja: "貼付失敗 · コピー済み", .ko: "붙여넣기 실패 · 복사됨", .fr: "Échec collage · Copié"],
        "hint_paste_failed_saved": [.en: "Direct paste failed — saved & copied (⌘V)", .zhHans: "直接落字失败，已存传音符笺并复制（⌘V）", .ja: "直接入力失敗 — 履歴保存・コピー済み (⌘V)", .ko: "직접 입력 실패 — 저장 및 복사됨 (⌘V)", .fr: "Collage direct échoué — copié (⌘V)"],
        "hint_clipboard_failed_saved": [.en: "Clipboard unavailable — saved in Inbox", .zhHans: "剪贴板暂不可用，已安全存入传音符笺", .ja: "クリップボード利用不可 — 履歴に保存済み", .ko: "클립보드 사용 불가 — 기록에 안전 저장됨", .fr: "Presse-papiers indisponible — enregistré"],
        "status_recording_cancelled": [.en: "Recording cancelled", .zhHans: "已取消本次传音", .ja: "録音をキャンセルしました", .ko: "녹음이 취소되었습니다", .fr: "Dictée annulée"],
        "hud_recording_cancelled": [.en: "Cancelled", .zhHans: "已取消录音", .ja: "キャンセル済み", .ko: "취소됨", .fr: "Annulé"],
        "clip_source_prev": [.en: "Previous Clipboard", .zhHans: "原剪贴板", .ja: "元のクリップボード", .ko: "이전 클립보드", .fr: "Presse-papiers précédent"],
        "status_duration_warn_fmt": [.en: "Recording limit approaching (%ds left)", .zhHans: "即将达到单次 120 秒上限（剩余 %d 秒）", .ja: "録音上限まであと %d 秒", .ko: "녹음 제한까지 %d초 남음", .fr: "Limite d'enregistrement dans %d s"],
        "status_fallback_fmt": [.en: "%@ warming up — using %@ for this turn", .zhHans: "%@ 准备中，本次暂用 %@ 传音", .ja: "%@ 準備中のため一時的に %@ を使用", .ko: "%@ 준비 중 — 이번 회차는 %@ 사용", .fr: "%@ en préparation — %@ utilisé"],
        "status_crash_recovered": [.en: "Recovered from an unexpected quit", .zhHans: "检测到上次异常退出，已自动恢复", .ja: "前回の異常終了から復旧しました", .ko: "이전 비정상 종료에서 복구되었습니다", .fr: "Récupéré après une fermeture inattendue"],
        "onboard_first_launch": [.en: "Ready! Hold your hotkey to speak. Auto-Enter is off by default (enable in Preferences).", .zhHans: "传音符箓已就绪：按住热键即可说话，松手即落字（可在「洞府御制」开启自动回车）。", .ja: "準備完了！キー長押しで音声入力できます（自動 Enter は環境設定で変更可）。", .ko: "준비 완료! 단축키를 길게 눌러 말하세요(자동 Enter는 환경설정에서 변경).", .fr: "Prêt ! Maintenez la touche pour dicter (Entrée auto désactivée par défaut)."],

        // Localized Error Descriptions
        "err_keychain_encoding": [.en: "Unable to encode secret for Keychain storage.", .zhHans: "无法编码密钥数据以存入钥匙串。", .ja: "キーチェーン用データのエンコードに失敗しました。", .ko: "키체인 저장용 데이터 인코딩에 실패했습니다.", .fr: "Impossible d'encoder le secret pour le Trousseau."],
        "err_keychain_osstatus": [.en: "Keychain access failed (OSStatus %d). Unlock your login keychain and try again.", .zhHans: "钥匙串访问失败（状态码 %d），请解锁登录钥匙串后重试。", .ja: "キーチェーンアクセス失敗 (OSStatus %d)。ログインキーチェーンをロック解除してください。", .ko: "키체인 접근 실패 (OSStatus %d). 로그인 키체인 잠금을 해제한 뒤 다시 시도하세요.", .fr: "Échec d'accès au Trousseau (OSStatus %d). Déverrouillez votre trousseau."],
        "err_keychain_osstatus_short": [.en: "Keychain error (OSStatus %d).", .zhHans: "钥匙串错误（状态码 %d）。", .ja: "キーチェーンエラー (OSStatus %d)。", .ko: "키체인 오류 (OSStatus %d).", .fr: "Erreur Trousseau (OSStatus %d)."],
        "err_audio_invalid_format": [.en: "Audio input device format is invalid.", .zhHans: "麦克风输入格式无效，请检查音频设备。", .ja: "マイク入力フォーマットが無効です。", .ko: "마이크 입력 형식이 유효하지 않습니다.", .fr: "Format d'entrée audio invalide."],
        "err_audio_converter": [.en: "Unable to initialize 16kHz PCM audio converter.", .zhHans: "无法初始化 16kHz 音频转换器。", .ja: "16kHz PCM 変換器の初期化に失敗しました。", .ko: "16kHz PCM 오디오 변환기를 초기화할 수 없습니다.", .fr: "Impossible d'initialiser le convertisseur audio 16 kHz."],
        "err_audio_device_changed": [.en: "Audio input device changed mid-recording.", .zhHans: "录音中途音频设备发生切换，请重试。", .ja: "録音中にオーディオ入力デバイスが変更されました。", .ko: "녹음 중 오디오 입력 장치가 변경되었습니다.", .fr: "Périphérique audio modifié pendant la dictée."],
        "err_audio_start_fmt": [.en: "Audio capture failed: %@", .zhHans: "音频采集启动失败：%@", .ja: "音声収録の開始に失敗：%@", .ko: "오디오 캡처 시작 실패: %@", .fr: "Échec de capture audio : %@"],
        "err_speech_unavailable_fmt": [.en: "Apple Speech is unavailable for %@.", .zhHans: "当前系统暂不支持 %@ 的语音识别。", .ja: "%@ の Apple 音声認識は利用できません。", .ko: "%@에 대한 Apple 음성 인식을 사용할 수 없습니다.", .fr: "Dictée Apple indisponible pour %@."],
        "err_speech_not_auth": [.en: "Speech Recognition permission is not granted.", .zhHans: "尚未授予语音识别权限。", .ja: "音声認識権限が許可されていません。", .ko: "음성 인식 권한이 허용되지 않았습니다.", .fr: "Autorisation de reconnaissance vocale non accordée."],
        "err_mic_not_auth": [.en: "Microphone permission is not granted.", .zhHans: "尚未授予麦克风权限。", .ja: "マイク権限が許可されていません。", .ko: "마이크 권한이 허용되지 않았습니다.", .fr: "Autorisation du micro non accordée."],
        "err_asr_invalid_url": [.en: "Invalid ASR API Base URL.", .zhHans: "语音接口地址格式无效。", .ja: "ASR API のベース URL が無効です。", .ko: "ASR API 기본 URL이 올바르지 않습니다.", .fr: "URL de base ASR invalide."],
        "err_asr_insecure_url": [.en: "HTTP is only allowed for localhost or private LAN IPs. Use HTTPS for remote APIs.", .zhHans: "远程接口必须使用 HTTPS，仅本机与局域网私网 IP 允许 HTTP。", .ja: "リモート API には HTTPS が必要です（HTTP は localhost/LAN のみ許可）。", .ko: "원격 API는 HTTPS만 허용됩니다(HTTP는 localhost/LAN 전용).", .fr: "HTTP autorisé uniquement en local/LAN. Utilisez HTTPS à distance."],
        "err_asr_missing_key": [.en: "ASR API Key is empty.", .zhHans: "请先填写语音接口密钥（API Key）。", .ja: "ASR API キーが空です。", .ko: "ASR API 키가 비어 있습니다.", .fr: "La clé API ASR est vide."],
        "err_asr_missing_model": [.en: "ASR Model name is empty.", .zhHans: "请先填写语音模型名称。", .ja: "ASR モデル名が空です。", .ko: "ASR 모델 이름이 비어 있습니다.", .fr: "Le nom du modèle ASR est vide."],
        "err_asr_http_fmt": [.en: "ASR HTTP %d: %@", .zhHans: "语音接口错误 (HTTP %d)：%@", .ja: "ASR HTTP %d：%@", .ko: "ASR HTTP %d: %@", .fr: "Erreur ASR HTTP %d : %@"],
        "err_asr_empty": [.en: "ASR returned an empty transcript.", .zhHans: "未识别到有效语音内容。", .ja: "認識結果が空でした。", .ko: "인식된 음성이 없습니다.", .fr: "Transcription vide."],
        "err_malformed_response": [.en: "Received an unreadable JSON response from the service.", .zhHans: "接口返回数据格式异常，无法解析。", .ja: "サーバーから無効な JSON 応答を受信しました。", .ko: "서비스에서 올바르지 않은 JSON 응답을 받았습니다.", .fr: "Réponse JSON illisible du service."],
        "err_disk_space_fmt": [.en: "Not enough free disk space (need %d MB, available %d MB).", .zhHans: "磁盘空间不足（需要约 %d MB，当前剩余 %d MB）。", .ja: "ディスク空き容量不足（必要 %d MB、空き %d MB）。", .ko: "디스크 공간 부족 (필요 %d MB, 사용 가능 %d MB).", .fr: "Espace disque insuffisant (%d Mo requis, %d Mo disponibles)."],
        "err_brew_missing": [.en: "Homebrew not found. Run: brew install whisper-cpp", .zhHans: "未检测到 Homebrew，请在终端运行：brew install whisper-cpp", .ja: "Homebrew が見つかりません: brew install whisper-cpp", .ko: "Homebrew를 찾을 수 없습니다: brew install whisper-cpp", .fr: "Homebrew introuvable. Exécutez : brew install whisper-cpp"],
        "err_brew_timeout": [.en: "Homebrew installation timed out after 5 minutes.", .zhHans: "Homebrew 安装超时（超过 5 分钟），请检查网络后重试。", .ja: "Homebrew のインストールがタイムアウトしました。", .ko: "Homebrew 설치 시간이 초과되었습니다.", .fr: "L'installation Homebrew a expiré."],
        "err_model_incomplete": [.en: "Downloaded model file is incomplete.", .zhHans: "模型文件下载不完整，请重试。", .ja: "モデルファイルが不完全です。", .ko: "다운로드한 모델 파일이 불완전합니다.", .fr: "Fichier modèle incomplet."],
        "err_model_sha256_fmt": [.en: "SHA-256 verification failed for %@.", .zhHans: "%@ 的 SHA-256 完整性校验失败，正在切换镜像重试。", .ja: "%@ の SHA-256 検証に失敗しました。", .ko: "%@의 SHA-256 무결성 검증에 실패했습니다.", .fr: "Échec de vérification SHA-256 pour %@."],
        "err_model_corrupted_fmt": [.en: "Model '%@' appears corrupted (SHA-256 mismatch). Please re-download it in Settings.", .zhHans: "模型「%@」校验异常，请前往设置删除后重新下载。", .ja: "モデル「%@」が破損しています。設定から再ダウンロードしてください。", .ko: "모델 '%@'이(가) 손상되었습니다. 설정에서 다시 다운로드하세요.", .fr: "Le modèle « %@ » semble corrompu. Veuillez le retélécharger."],
        "err_whisper_runtime_missing": [.en: "Local Whisper runtime not installed. Open Settings → Voice Engine to install.", .zhHans: "本地 Whisper 推理引擎未安装，请在「传音法阵」一键安装。", .ja: "ローカル Whisper ランタイムが未導入です。設定から導入してください。", .ko: "로컬 Whisper 런타임이 설치되지 않았습니다. 설정에서 설치하세요.", .fr: "Moteur Whisper local non installé. Installez-le dans Réglages."],
        "err_whisper_model_missing_fmt": [.en: "Local model '%@' is not downloaded yet.", .zhHans: "离线模型「%@」尚未下载。", .ja: "ローカルモデル「%@」が未ダウンロードです。", .ko: "로컬 모델 '%@'이(가) 아직 다운로드되지 않았습니다.", .fr: "Modèle local « %@ » non téléchargé."],
        "err_whisper_failed_fmt": [.en: "Local Whisper failed: %@", .zhHans: "本地 Whisper 推理失败：%@", .ja: "ローカル Whisper 失敗：%@", .ko: "로컬 Whisper 실패: %@", .fr: "Échec Whisper local : %@"],
        "err_whisper_server_unavail": [.en: "Resident server unavailable", .zhHans: "本地常驻服务暂不可用", .ja: "常駐サーバーに接続できません", .ko: "로컬 상주 서버에 연결할 수 없습니다", .fr: "Serveur local indisponible"],
        "err_whisper_cli_timeout": [.en: "Local Whisper timed out (60s)", .zhHans: "本地 Whisper 推理超时（60 秒）", .ja: "ローカル Whisper がタイムアウトしました (60秒)", .ko: "로컬 Whisper 시간 초과 (60초)", .fr: "Délai Whisper local dépassé (60 s)"],
        "err_no_speech": [.en: "No speech detected.", .zhHans: "未检测到语音。", .ja: "音声が検出されませんでした。", .ko: "음성이 감지되지 않았습니다.", .fr: "Aucune parole détectée."],
        "err_qwen3_arch": [.en: "Local Qwen3-ASR (MLX) requires Apple Silicon (M1 or newer).", .zhHans: "本机千问 Qwen3-ASR（MLX）仅支持 Apple Silicon（M1 及以上芯片）。", .ja: "ローカル Qwen3-ASR (MLX) には Apple Silicon (M1 以降) が必要です。", .ko: "로컬 Qwen3-ASR (MLX)은 Apple Silicon (M1 이상)이 필요합니다.", .fr: "Qwen3-ASR local (MLX) requiert Apple Silicon (M1 ou plus récent)."],
        "err_qwen3_not_installed": [.en: "Local Qwen3-ASR MLX runtime is not installed yet.", .zhHans: "本机千问 Qwen3-ASR 运行环境尚未安装。", .ja: "ローカル Qwen3-ASR ランタイムが未導入です。", .ko: "로컬 Qwen3-ASR 런타임이 아직 설치되지 않았습니다.", .fr: "L'environnement Qwen3-ASR MLX n'est pas encore installé."],
        "err_qwen3_bootstrap_fmt": [.en: "Qwen3-ASR runtime setup failed: %@", .zhHans: "千问 Qwen3-ASR 运行环境安装失败：%@", .ja: "Qwen3-ASR 環境構築に失敗：%@", .ko: "Qwen3-ASR 환경 설치 실패: %@", .fr: "Échec installation Qwen3-ASR : %@"],
        "err_qwen3_daemon_fmt": [.en: "Qwen3-ASR daemon unavailable: %@", .zhHans: "千问 Qwen3-ASR 本地服务不可用：%@", .ja: "Qwen3-ASR デーモン利用不可：%@", .ko: "Qwen3-ASR 데몬 사용 불가: %@", .fr: "Démon Qwen3-ASR indisponible : %@"],
        "err_qwen3_timeout": [.en: "Installation timed out after 10 minutes.", .zhHans: "安装超时（超过 10 分钟），请检查网络连接后重试。", .ja: "インストールがタイムアウトしました（10分）。", .ko: "설치 시간이 초과되었습니다 (10분).", .fr: "Installation expirée après 10 minutes."],
        "err_llm_invalid_url": [.en: "Invalid LLM API Base URL.", .zhHans: "大模型接口地址格式无效。", .ja: "LLM API のベース URL が無効です。", .ko: "LLM API 기본 URL이 올바르지 않습니다.", .fr: "URL de base LLM invalide."],
        "err_llm_insecure_url": [.en: "HTTP is only allowed for localhost or private LAN endpoints. Use HTTPS for remote APIs.", .zhHans: "远程大模型接口必须使用 HTTPS，仅本机与局域网允许 HTTP。", .ja: "リモート API には HTTPS が必要です（HTTP は localhost/LAN のみ）。", .ko: "원격 API는 HTTPS만 허용됩니다(HTTP는 localhost/LAN 전용).", .fr: "HTTP réservé à localhost/LAN. Utilisez HTTPS pour les API distantes."],
        "err_llm_redirect_fmt": [.en: "Blocked unsafe or cross-origin HTTP redirect to %@.", .zhHans: "已拦截不安全或跨域的重定向请求：%@", .ja: "安全でないリダイレクトをブロックしました：%@", .ko: "안전하지 않거나 교차 출처인 리디렉션을 차단했습니다: %@", .fr: "Redirection HTTP non sécurisée bloquée vers %@."],
        "err_llm_missing_key": [.en: "LLM API Key is empty.", .zhHans: "请先填写大模型 API Key。", .ja: "LLM API キーが空です。", .ko: "LLM API 키가 비어 있습니다.", .fr: "La clé API LLM est vide."],
        "err_llm_missing_model": [.en: "LLM Model name is empty.", .zhHans: "请先填写大模型名称。", .ja: "LLM モデル名が空です。", .ko: "LLM 모델 이름이 비어 있습니다.", .fr: "Le nom du modèle LLM est vide."],
        "err_llm_http_fmt": [.en: "LLM HTTP %d: %@", .zhHans: "大模型接口错误 (HTTP %d)：%@", .ja: "LLM HTTP %d：%@", .ko: "LLM HTTP %d: %@", .fr: "Erreur LLM HTTP %d : %@"],
        "err_llm_truncated_fmt": [.en: "LLM output was incomplete (finish_reason=%@).", .zhHans: "大模型输出被截断（%@），已退回原文。", .ja: "LLM 出力が途中で終了しました (%@)。", .ko: "LLM 출력이 잘렸습니다 (%@).", .fr: "Sortie LLM tronquée (%@)."],
        "err_llm_suspicious": [.en: "LLM output deviated excessively from the original transcript and was rejected.", .zhHans: "大模型改写偏离原意或改动了关键数字/否定词，已自动驳回并保留原文。", .ja: "原文から大きく逸脱したため、AI 補正を破棄し原文を維持しました。", .ko: "원문에서 과도하게 벗어나 AI 교정을 거부하고 원문을 유지했습니다.", .fr: "Réécriture trop éloignée du texte d'origine, rejetée par sécurité."],
        "err_llm_cmd_no_change": [.en: "The model could not apply this edit instruction — original text kept unchanged.", .zhHans: "模型无法按该指令改写，已保持选中原文不变。", .ja: "この指示を適用できなかったため、元のテキストを維持しました。", .ko: "이 명령을 적용할 수 없어 원본 텍스트를 그대로 유지했습니다.", .fr: "Instruction impossible à appliquer — texte original conservé."],
        "err_llm_empty": [.en: "LLM returned an empty response.", .zhHans: "大模型返回内容为空。", .ja: "LLM から空の応答が返されました。", .ko: "LLM에서 빈 응답이 반환되었습니다.", .fr: "Réponse LLM vide."],

        // Settings Status Banners (Localized)
        "status_endpoint_ok": [.en: "Endpoint reachable", .zhHans: "接口连通正常", .ja: "接続確認OK", .ko: "엔드포인트 연결됨", .fr: "Point de terminaison accessible"],
        "status_endpoint_auth_ok": [.en: "Endpoint reachable & authenticated", .zhHans: "接口连通且鉴权通过", .ja: "接続・認証OK", .ko: "연결 및 인증 완료", .fr: "Accessible et authentifié"],
        "status_qwen3_installing": [.en: "Preparing isolated MLX runtime (uv + Python 3.12 + mlx-audio)…", .zhHans: "正在部署独立 MLX 运行环境（uv + Python 3.12 + mlx-audio）…", .ja: "独立 MLX ランタイムを構築中…", .ko: "독립 MLX 런타임 설치 중…", .fr: "Préparation de l'environnement MLX isolé…"],
        "status_qwen3_ready": [.en: "Qwen3-ASR MLX runtime ready", .zhHans: "千问 Qwen3-ASR MLX 环境已就绪", .ja: "Qwen3-ASR MLX 準備完了", .ko: "Qwen3-ASR MLX 준비 완료", .fr: "Environnement Qwen3-ASR MLX prêt"],
        "status_qwen3_activated": [.en: "Switched to Local Qwen3-ASR (Apple Silicon MLX).", .zhHans: "已切换至本机千问 Qwen3-ASR（Apple Silicon MLX）。", .ja: "ローカル Qwen3-ASR (MLX) に切り替えました。", .ko: "로컬 Qwen3-ASR (MLX)로 전환되었습니다.", .fr: "Basculé sur Qwen3-ASR local (MLX)."],
        "status_qwen3_installed_active": [.en: "Local Qwen3-ASR (MLX) installed and activated!", .zhHans: "本机千问 Qwen3-ASR（MLX）已安装并启用！", .ja: "ローカル Qwen3-ASR (MLX) を導入し有効化しました！", .ko: "로컬 Qwen3-ASR (MLX) 설치 및 활성화 완료!", .fr: "Qwen3-ASR local (MLX) installé et activé !"],
        "status_lang_set_fmt": [.en: "Language set to %@", .zhHans: "听音语种已切换为：%@", .ja: "認識言語を %@ に設定しました", .ko: "인식 언어 설정됨: %@", .fr: "Langue définie sur %@"],
        "status_apple_activated": [.en: "Switched to Apple Speech (Built-in).", .zhHans: "已切换至系统自带语音（Apple Speech）。", .ja: "Apple 音声認識に切り替えました。", .ko: "Apple 음성 인식으로 전환했습니다.", .fr: "Basculé sur Dictée Apple."],
        "status_lan_selected_fmt": [.en: "Selected LAN node %@ (%@)", .zhHans: "已选定局域网节点 %@（%@）", .ja: "LAN ノード %@ (%@) を選択", .ko: "LAN 노드 선택됨: %@ (%@)", .fr: "Nœud LAN sélectionné : %@ (%@)"],
        "status_cloud_active_fmt": [.en: "Cloud ASR (%@) is now active!", .zhHans: "云端接口（%@）已保存并启用！", .ja: "クラウド ASR (%@) を有効化しました！", .ko: "클라우드 ASR (%@) 활성화 완료!", .fr: "ASR Cloud (%@) activé !"],
        "status_lan_active_fmt": [.en: "LAN Node (%@) is now active!", .zhHans: "局域网节点（%@）已保存并启用！", .ja: "LAN ノード (%@) を有効化しました！", .ko: "LAN 노드 (%@) 활성화 완료!", .fr: "Nœud LAN (%@) activé !"],
        "status_brew_installing": [.en: "Installing whisper.cpp Metal runtime via Homebrew…", .zhHans: "正在通过 Homebrew 安装 whisper.cpp Metal 推理引擎…", .ja: "Homebrew で whisper.cpp をインストール中…", .ko: "Homebrew로 whisper.cpp 설치 중…", .fr: "Installation de whisper.cpp via Homebrew…"],
        "status_brew_ready": [.en: "whisper.cpp Metal runtime ready!", .zhHans: "whisper.cpp Metal 推理引擎已就绪！", .ja: "whisper.cpp Metal ランタイム準備完了！", .ko: "whisper.cpp Metal 런타임 준비 완료!", .fr: "Moteur whisper.cpp Metal prêt !"],
        "status_install_runtime_first": [.en: "Install the whisper.cpp Metal runtime first.", .zhHans: "请先安装本地 whisper.cpp 推理引擎。", .ja: "先に whisper.cpp ランタイムをインストールしてください。", .ko: "먼저 whisper.cpp 런타임을 설치하세요.", .fr: "Installez d'abord le moteur whisper.cpp."],
        "status_download_model_first_fmt": [.en: "Download %@ first.", .zhHans: "请先下载模型：%@。", .ja: "先に %@ をダウンロードしてください。", .ko: "먼저 %@ 모델을 다운로드하세요.", .fr: "Téléchargez d'abord %@."],
        "status_whisper_active_fmt": [.en: "%@ (On-Device Metal) is now active!", .zhHans: "%@（本机离线加速）已启用！", .ja: "%@（オンデバイス Metal）を有効化しました！", .ko: "%@ (온디바이스 Metal) 활성화 완료!", .fr: "%@ (Metal local) activé !"],
        "status_download_cancelled": [.en: "Download cancelled.", .zhHans: "已取消模型下载。", .ja: "ダウンロードをキャンセルしました。", .ko: "다운로드가 취소되었습니다.", .fr: "Téléchargement annulé."],
        "status_connecting_fmt": [.en: "Connecting to %@…", .zhHans: "正在连接 %@…", .ja: "%@ に接続中…", .ko: "%@ 연결 중…", .fr: "Connexion à %@…"],
        "status_downloading_fmt": [.en: "Downloading %@ (%@)…", .zhHans: "正在下载 %@（%@）…", .ja: "%@ (%@) をダウンロード中…", .ko: "%@ (%@) 다운로드 중…", .fr: "Téléchargement de %@ (%@)…"],
        "status_downloaded_active_fmt": [.en: "Downloaded & activated %@!", .zhHans: "%@ 下载完成并已自动启用！", .ja: "%@ をダウンロードして有効化しました！", .ko: "%@ 다운로드 및 활성화 완료!", .fr: "%@ téléchargé et activé !"],
        "status_downloaded_need_rt": [.en: "Model downloaded! Install runtime to activate.", .zhHans: "模型已下载完成！请安装本地推理引擎以启用。", .ja: "ダウンロード完了！ランタイムを導入して有効化してください。", .ko: "모델 다운로드 완료! 런타임을 설치해 활성화하세요.", .fr: "Modèle téléchargé ! Installez le moteur pour l'activer."],
        "status_download_failed_fmt": [.en: "Download failed: %@", .zhHans: "下载失败：%@", .ja: "ダウンロード失敗：%@", .ko: "다운로드 실패: %@", .fr: "Échec du téléchargement : %@"],
        "status_model_removed_fmt": [.en: "Removed %@.", .zhHans: "已删除本地模型：%@。", .ja: "%@ を削除しました。", .ko: "%@ 삭제 완료.", .fr: "%@ supprimé."],
        "status_testing_asr": [.en: "Testing ASR endpoint…", .zhHans: "正在测试语音接口连通性…", .ja: "ASR 接続をテスト中…", .ko: "ASR 연결 테스트 중…", .fr: "Test du point de terminaison ASR…"],
        "status_connected_fmt": [.en: "Connected: %@", .zhHans: "连通成功：%@", .ja: "接続成功：%@", .ko: "연결 성공: %@", .fr: "Connecté : %@"],
        "status_llm_need_key": [.en: "Paste an API Key first to enable AI Refinement.", .zhHans: "请先填入大模型 API Key 再开启神识润色。", .ja: "AI 補正を有効にするには API キーを入力してください。", .ko: "AI 교정을 켜려면 먼저 API 키를 입력하세요.", .fr: "Saisissez une clé API avant d'activer l'affinage IA."],
        "status_llm_enabled": [.en: "AI Refinement enabled.", .zhHans: "已开启神识润色。", .ja: "AI 補正を有効にしました。", .ko: "AI 교정이 켜졌습니다.", .fr: "Affinage IA activé."],
        "status_llm_disabled": [.en: "AI Refinement disabled.", .zhHans: "已关闭神识润色。", .ja: "AI 補正を無効にしました。", .ko: "AI 교정이 꺼졌습니다.", .fr: "Affinage IA désactivé."],
        "status_testing_llm": [.en: "Testing LLM connection…", .zhHans: "正在测试大模型连通性…", .ja: "LLM 接続をテスト中…", .ko: "LLM 연결 테스트 중…", .fr: "Test de connexion LLM…"],
        "status_llm_connected_fmt": [.en: "Connected! Sample: %@", .zhHans: "连通成功！试音结果：%@", .ja: "接続成功！サンプル：%@", .ko: "연결 성공! 예시: %@", .fr: "Connecté ! Exemple : %@"],
        "status_llm_saved_cleared": [.en: "Saved (API Key removed from Keychain).", .zhHans: "已保存（已从系统钥匙串移除密钥）。", .ja: "保存しました（キーチェーンからキーを削除）。", .ko: "저장됨 (키체인에서 API 키 삭제됨).", .fr: "Enregistré (clé retirée du Trousseau)."],
        "status_llm_saved": [.en: "AI settings saved.", .zhHans: "神识大模型配置已保存。", .ja: "AI 設定を保存しました。", .ko: "AI 설정이 저장되었습니다.", .fr: "Réglages IA enregistrés."],
        "status_hotkey_rejected": [.en: "Regular typing keys (letters, numbers, Space, Return, Delete) cannot be bound as single Push-to-Talk keys. Use a modifier or F5–F10 / F13–F20.", .zhHans: "常规打字键（字母、数字、空格、回车、退格）不可设为单键传音热键，请选择修饰键或 F5–F10 / F13–F20 功能键。", .ja: "通常の文字キーや Space/Return は設定できません。修飾キーまたは F5–F10 / F13–F20 を選んでください。", .ko: "일반 문자·숫자·Space·Return 키는 단축키로 지정할 수 없습니다. 보조키 또는 F5–F10 / F13–F20을 선택하세요.", .fr: "Les touches de saisie courantes sont interdites. Utilisez un modificateur ou F5–F10 / F13–F20."],
        "status_hotkey_sys_conflict": [.en: "Key combinations conflict with macOS system shortcuts. Press a single modifier or F5–F10 / F13–F20 key.", .zhHans: "组合键易与 macOS 系统快捷键冲突，请单独按下修饰键（如 Right ⌥ / Right ⌃）或 F5–F10 / F13–F20。", .ja: "組み合わせキーは macOS のシステムショートカットと競合します。単一の修飾キーまたは F5–F10 / F13–F20 を押してください。", .ko: "조합 키는 macOS 시스템 단축키와 충돌합니다. 단일 보조키 또는 F5–F10 / F13–F20을 눌러주세요.", .fr: "Les combinaisons entrent en conflit avec macOS. Appuyez sur un seul modificateur ou F5–F10 / F13–F20."],
        "status_hotkey_capslock_conflict": [.en: "CapsLock is reserved by macOS for input-source switching. Choose Right ⌥, Right ⌃, or F5–F10.", .zhHans: "CapsLock 默认被 macOS 用于切换中英文输入法，请改选 Right ⌥、Right ⌃ 或 F5–F10。", .ja: "CapsLock は macOS の入力ソース切替と競合します。Right ⌥・Right ⌃・F5–F10 を推奨します。", .ko: "CapsLock은 macOS 입력기 전환과 충돌합니다. Right ⌥, Right ⌃ 또는 F5–F10을 선택하세요.", .fr: "Verr. Maj est réservée au changement de langue macOS. Choisissez Right ⌥, Right ⌃ ou F5–F10."],
        "status_hotkey_fn_sys_conflict": [.en: "F1–F4 and F11–F12 conflict with macOS brightness, Mission Control, or volume presets. Try F5–F10 or F13–F20.", .zhHans: "F1–F4 与 F11–F12 与 macOS 亮度、调度中心或音量系统预置冲突，建议改用 F5–F10、F13–F20 或修饰键。", .ja: "F1–F4 と F11–F12 は macOS の輝度・Mission Control・音量と競合します。F5–F10 または F13–F20 を推奨します。", .ko: "F1–F4 및 F11–F12는 macOS 밝기·Mission Control·음량과 충돌합니다. F5–F10 또는 F13–F20을 권장합니다.", .fr: "F1–F4 et F11–F12 entrent en conflit avec les raccourcis système macOS. Essayez F5–F10 ou F13–F20."],
        "status_hotkey_detected_fmt": [.en: "Detected & bound: %@ (no system conflict)", .zhHans: "已自动检测并绑定：%@（无系统预置冲突）", .ja: "自動検出して設定：%@（システム競合なし）", .ko: "자동 감지 및 적용: %@ (시스템 충돌 없음)", .fr: "Détecté et lié : %@ (aucun conflit système)"],
        "btn_auto_detect_key": [.en: "Auto-Detect Key", .zhHans: "自动检测按键", .ja: "キーを自動検出", .ko: "키 자동 감지", .fr: "Détecter une touche"],
        "btn_detecting_key": [.en: "Press desired key (Esc cancel)…", .zhHans: "请按下想要的按键（Esc 取消）…", .ja: "キーを押してください (Esc 取消)…", .ko: "원하는 키를 누르세요 (Esc 취소)…", .fr: "Appuyez sur une touche (Échap)…"],
        "inbox_limit_label": [.en: "Max", .zhHans: "上限", .ja: "上限", .ko: "최대", .fr: "Max"],
        "status_diag_copied": [.en: "Redacted diagnostics copied to clipboard.", .zhHans: "脱敏诊断报告已复制到剪贴板。", .ja: "診断情報をクリップボードにコピーしました。", .ko: "진단 정보를 클립보드에 복사했습니다.", .fr: "Diagnostic anonymisé copié dans le presse-papiers."],
        "status_exported_fmt": [.en: "Exported to %@", .zhHans: "已导出至 %@", .ja: "%@ に書き出しました", .ko: "%@에 내보냈습니다", .fr: "Exporté vers %@"],
        "status_erased_all": [.en: "All local history, profile, and Keychain secrets erased.", .zhHans: "已彻底清除所有本机历史、声纹画像与钥匙串密钥。", .ja: "すべてのローカル履歴・プロファイル・キーを削除しました。", .ko: "모든 로컬 기록, 음성 프로필 및 키체인 키를 삭제했습니다.", .fr: "Toutes les données locales et clés ont été effacées."],

        // Common Buttons, Badges, Dialogs & Accessibility
        "btn_active": [.en: "Active ✓", .zhHans: "启用中 ✓", .ja: "使用中 ✓", .ko: "사용 중 ✓", .fr: "Actif ✓"],
        "btn_activate": [.en: "Activate", .zhHans: "启用", .ja: "有効化", .ko: "활성화", .fr: "Activer"],
        "btn_download": [.en: "Download", .zhHans: "下载", .ja: "ダウンロード", .ko: "다운로드", .fr: "Télécharger"],
        "btn_cancel": [.en: "Cancel", .zhHans: "取消", .ja: "キャンセル", .ko: "취소", .fr: "Annuler"],
        "btn_close": [.en: "Close", .zhHans: "关闭", .ja: "閉じる", .ko: "닫기", .fr: "Fermer"],
        "btn_test": [.en: "Test", .zhHans: "测试连通", .ja: "接続テスト", .ko: "연결 테스트", .fr: "Tester"],
        "btn_save": [.en: "Save", .zhHans: "保存", .ja: "保存", .ko: "저장", .fr: "Enregistrer"],
        "btn_save_activate": [.en: "Save & Activate", .zhHans: "保存并启用", .ja: "保存して有効化", .ko: "저장 및 활성화", .fr: "Enregistrer et activer"],
        "btn_clear": [.en: "Clear", .zhHans: "清空", .ja: "消去", .ko: "지우기", .fr: "Effacer"],
        "btn_delete": [.en: "Delete", .zhHans: "删除", .ja: "削除", .ko: "삭제", .fr: "Supprimer"],
        "btn_refresh": [.en: "Refresh", .zhHans: "刷新", .ja: "更新", .ko: "새로고침", .fr: "Actualiser"],
        "btn_reset": [.en: "Reset", .zhHans: "重置", .ja: "リセット", .ko: "초기화", .fr: "Réinitialiser"],
        "btn_export": [.en: "Export", .zhHans: "导出", .ja: "書き出し", .ko: "내보내기", .fr: "Exporter"],
        "btn_copy_diag": [.en: "Copy Diagnostics", .zhHans: "复制脱敏诊断", .ja: "診断情報をコピー", .ko: "진단 정보 복사", .fr: "Copier le diagnostic"],
        "btn_erase_all": [.en: "Erase All Local Data…", .zhHans: "彻底清除本机数据…", .ja: "全ローカルデータを消去…", .ko: "모든 로컬 데이터 삭제…", .fr: "Effacer toutes les données…"],
        "btn_open_settings": [.en: "Grant", .zhHans: "前往授权", .ja: "設定を開く", .ko: "권한 허용", .fr: "Autoriser"],
        "btn_copy_cli_update": [.en: "Copy Upgrade Command", .zhHans: "复制终端升级命令", .ja: "更新コマンドをコピー", .ko: "업데이트 명령 복사", .fr: "Copier la commande"],
        "lbl_granted": [.en: "Granted", .zhHans: "已授权", .ja: "許可済み", .ko: "허용됨", .fr: "Accordé"],
        "lbl_provider": [.en: "Provider", .zhHans: "服务商", .ja: "プロバイダ", .ko: "제공자", .fr: "Fournisseur"],
        "lbl_model": [.en: "Model", .zhHans: "模型", .ja: "モデル", .ko: "모델", .fr: "Modèle"],
        "lbl_mirror": [.en: "Mirror", .zhHans: "下载源", .ja: "ミラー", .ko: "미러", .fr: "Miroir"],
        "lbl_base_url": [.en: "URL", .zhHans: "接口地址", .ja: "URL", .ko: "주소", .fr: "URL"],
        "lbl_api_key": [.en: "API Key", .zhHans: "密钥", .ja: "API キー", .ko: "API 키", .fr: "Clé API"],
        "lbl_token": [.en: "Token", .zhHans: "令牌", .ja: "トークン", .ko: "토큰", .fr: "Jeton"],
        "lbl_custom": [.en: "Custom", .zhHans: "自定义", .ja: "カスタム", .ko: "사용자 지정", .fr: "Personnalisé"],
        "lbl_more": [.en: "Show more", .zhHans: "展开全文", .ja: "もっと見る", .ko: "더 보기", .fr: "Afficher plus"],
        "lbl_less": [.en: "Show less", .zhHans: "收起", .ja: "閉じる", .ko: "접기", .fr: "Réduire"],
        "a11y_on": [.en: "On", .zhHans: "开启", .ja: "オン", .ko: "켜짐", .fr: "Activé"],
        "a11y_off": [.en: "Off", .zhHans: "关闭", .ja: "オフ", .ko: "꺼짐", .fr: "Désactivé"],
        "a11y_show_secret": [.en: "Toggle API key visibility", .zhHans: "显示或隐藏密钥", .ja: "キー表示の切り替え", .ko: "API 키 표시 전환", .fr: "Afficher ou masquer la clé"],
        "a11y_clear_field": [.en: "Clear field", .zhHans: "清空输入框", .ja: "入力欄をクリア", .ko: "입력 지우기", .fr: "Effacer le champ"],
        "a11y_copy_item": [.en: "Copy text", .zhHans: "复制文本", .ja: "テキストをコピー", .ko: "텍스트 복사", .fr: "Copier le texte"],
        "a11y_restore_clip": [.en: "Restore to clipboard", .zhHans: "还原到剪贴板", .ja: "クリップボードに復元", .ko: "클립보드에 복원", .fr: "Restaurer dans le presse-papiers"],
        "a11y_delete_item": [.en: "Delete entry", .zhHans: "删除此项", .ja: "項目を削除", .ko: "항목 삭제", .fr: "Supprimer l'entrée"],
        "a11y_delete_model": [.en: "Delete local model", .zhHans: "删除离线模型", .ja: "ローカルモデルを削除", .ko: "로컬 모델 삭제", .fr: "Supprimer le modèle local"],

        // Confirmation Alerts
        "confirm_clear_history_t": [.en: "Clear all transcripts?", .zhHans: "确认清空全部传音记录？", .ja: "すべての履歴を消去しますか？", .ko: "모든 받아쓰기 기록을 지울까요?", .fr: "Effacer tout l'historique ?"],
        "confirm_clear_history_m": [.en: "This permanently removes all saved dictations from this Mac.", .zhHans: "清空后将永久删除本机所有传音历史，无法恢复。", .ja: "この Mac に保存された履歴は完全に削除されます。", .ko: "이 Mac에 저장된 모든 받아쓰기 기록이 영구 삭제됩니다.", .fr: "Cette action supprime définitivement toutes les dictées enregistrées."],
        "confirm_clear_clip_t": [.en: "Clear clipboard history?", .zhHans: "确认清空剪贴板旧录？", .ja: "クリップボード履歴を消去しますか？", .ko: "클립보드 기록을 지울까요?", .fr: "Effacer l'historique du presse-papiers ?"],
        "confirm_delete_model_t": [.en: "Delete local Whisper model?", .zhHans: "确认删除该离线模型？", .ja: "このローカルモデルを削除しますか？", .ko: "이 로컬 모델을 삭제할까요?", .fr: "Supprimer ce modèle local ?"],
        "confirm_reset_profile_t": [.en: "Reset local voice profile?", .zhHans: "确认重置本机声纹与常用词记忆？", .ja: "ローカル音声プロファイルをリセットしますか？", .ko: "로컬 음성 프로필을 초기화할까요?", .fr: "Réinitialiser le profil vocal local ?"],
        "confirm_erase_all_t": [.en: "Erase all Voice data?", .zhHans: "确认彻底清除所有本机数据与密钥？", .ja: "すべてのローカルデータとキーを削除しますか？", .ko: "모든 로컬 데이터와 API 키를 삭제할까요?", .fr: "Effacer toutes les données Voice ?"],
        "confirm_erase_all_m": [.en: "Deletes dictation history, clipboard history, voice profile, and Keychain API keys.", .zhHans: "将删除所有传音符笺、剪贴板旧录、声纹记忆与钥匙串 API 密钥，此操作不可撤销。", .ja: "履歴・クリップボード・音声プロファイル・キーチェーン内の API キーを削除します。", .ko: "받아쓰기 기록, 클립보드, 음성 프로필 및 키체인 API 키를 모두 삭제합니다.", .fr: "Supprime l'historique, le presse-papiers, le profil vocal et les clés du Trousseau."],
        "confirm_discard_unsaved_t": [.en: "Unsaved changes", .zhHans: "存在未保存的接口配置", .ja: "未保存の変更があります", .ko: "저장되지 않은 변경 사항", .fr: "Modifications non enregistrées"],
        "confirm_discard_unsaved_m": [.en: "You edited API settings without saving. Close anyway?", .zhHans: "您修改了语音或大模型接口配置但尚未点击保存，确定放弃并关闭吗？", .ja: "API 設定の変更が保存されていません。破棄して閉じますか？", .ko: "API 설정 변경 사항이 저장되지 않았습니다. 저장하지 않고 닫을까요?", .fr: "Vos réglages API ne sont pas enregistrés. Fermer quand même ?"],
        "btn_discard_close": [.en: "Discard & Close", .zhHans: "放弃并关闭", .ja: "破棄して閉じる", .ko: "저장 안 함", .fr: "Ignorer et fermer"],
        "btn_keep_editing": [.en: "Keep Editing", .zhHans: "继续编辑", .ja: "編集を続ける", .ko: "계속 편집", .fr: "Continuer"],

        // Voice Engine Tab
        "engine_eyebrow": [.en: "SPEECH ENGINE", .zhHans: "传音法阵", .ja: "音声認識", .ko: "음성 인식", .fr: "MOTEUR VOCAL"],
        "engine_title": [.en: "Voice Engine", .zhHans: "语音引擎", .ja: "音声エンジン", .ko: "음성 엔진", .fr: "Moteur vocal"],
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
        "cat_lan": [.en: "LAN Local ASR", .zhHans: "局域网本地模型", .ja: "LAN ローカル", .ko: "LAN 로컬", .fr: "ASR réseau local"],
        "cat_lan_sub": [.en: "Home / Office GPU", .zhHans: "内网算力机", .ja: "ローカル GPU", .ko: "로컬 GPU 노드", .fr: "Serveur GPU local"],

        "local_whisper_title": [.en: "Local Whisper (Metal)", .zhHans: "本地离线 Whisper", .ja: "ローカル Whisper", .ko: "로컬 Whisper", .fr: "Whisper local"],
        "local_whisper_tag": [.en: "3 Models", .zhHans: "3 款离线模型", .ja: "3 モデル", .ko: "3개 모델", .fr: "3 modèles"],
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
        "apple_sub": [.en: "Zero setup, prefers on-device Apple recognition when available.", .zhHans: "开箱即用，优先调用本机离线语音识别。", .ja: "設定不要、可能な限りオンデバイスで即時認識します。", .ko: "설정 불필요, 가능한 경우 온디바이스 음성 인식을 우선 사용합니다.", .fr: "Sans configuration, privilégie la reconnaissance sur l'appareil."],

        "cloud_title": [.en: "Cloud ASR API", .zhHans: "云端多语接口", .ja: "クラウド ASR", .ko: "클라우드 ASR", .fr: "API ASR Cloud"],
        "cloud_sub": [.en: "Fastest multilingual & code-switching accuracy. Key stored in Keychain.", .zhHans: "中英日韩法混说最准，密钥存于系统钥匙串。", .ja: "多言語混在に最適。キーはキーチェーン保存。", .ko: "다국어 혼용 최고 정확도. 키체인 암호화 저장.", .fr: "Précision multilingue maximale. Clé dans le Trousseau."],

        "lan_title": [.en: "LAN Local ASR Server", .zhHans: "局域网本地 ASR 模型", .ja: "LAN ローカル ASR", .ko: "LAN 로컬 ASR 서버", .fr: "Serveur ASR local"],
        "lan_sub": [
            .en: "Connect to a Whisper / FunASR server on your local RFC1918 network.",
            .zhHans: "直连本机或局域网 GPU 机器上的 Whisper / FunASR 服务，免发热、零费用。",
            .ja: "LAN 内の Whisper / FunASR サーバーへ直接接続します。",
            .ko: "사내/가정 LAN의 Whisper / FunASR 서버에 직접 연결합니다.",
            .fr: "Connectez un serveur Whisper / FunASR sur votre réseau local."
        ],
        "scan_lan": [.en: "Scan LAN", .zhHans: "扫描局域网", .ja: "スキャン", .ko: "LAN 스캔", .fr: "Scanner"],
        "scanning_lan": [.en: "Scanning…", .zhHans: "扫描中…", .ja: "スキャン中…", .ko: "스캔 중…", .fr: "Scan…"],

        // AI & Commands Tab
        "ai_eyebrow": [.en: "AI REFINEMENT", .zhHans: "神识润色", .ja: "AI 補正", .ko: "AI 교정", .fr: "AFFINAGE IA"],
        "ai_title": [.en: "AI Refinement & Commands", .zhHans: "神识润色与指令", .ja: "AI 補正と音声コマンド", .ko: "AI 교정 및 명령", .fr: "IA & commandes"],
        "ai_sub": [
            .en: "Fix ASR typos and strip spoken filler words without altering intent; highlight + Tab to rewrite.",
            .zhHans: "修正同音错字与技术词、自动滤除口语废话；选中文本按 Tab 可语音改写。",
            .ja: "誤認識の修正と口癖・フィラー除去。選択テキストを音声で書き換え可能。",
            .ko: "오인식 교정 및 말버릇·군더더기 제거, 선택 텍스트 음성 수정 지원.",
            .fr: "Corrige l'ASR et retire les tics de langage sans déformer le sens ; sélection + Tab pour réécrire."
        ],
        "ai_toggle_title": [.en: "AI Refinement & Filler Cleanup", .zhHans: "开启神识润色", .ja: "AI 補正・フィラー除去", .ko: "AI 교정 및 군더더기 제거", .fr: "Affinage IA et nettoyage"],
        "ai_toggle_sub": [.en: "Fixes homophones, tech terms & punctuation, and trims filler words (um, uh, like, 嗯/那个).", .zhHans: "修错字、补标点，并自动去掉口语废话与语气词（嗯、啊、那个、就是说），保留原意。", .ja: "誤字・専門用語を修正し、えー・あの等のフィラーを除去。", .ko: "오타·전문용어 교정 및 음/그/어 같은 군더더기 제거.", .fr: "Corrige les termes techniques et supprime les hésitations orales."],
        "ai_privacy_title": [.en: "Include Local Vocabulary & Accent", .zhHans: "向大模型附带本机词库与口音", .ja: "ローカル語彙・アクセントを送信", .ko: "로컬 어휘·억양 전송", .fr: "Envoyer le vocabulaire local"],
        "ai_privacy_sub": [.en: "Off by default. Enable to send your custom terms and accent hint to your LLM.", .zhHans: "默认关闭；开启后才会随请求发送自定义词库与口音提示。", .ja: "既定オフ。有効時のみ語彙とアクセント情報を送信。", .ko: "기본 꺼짐. 켜면 사용자 어휘와 억양 힌트를 전송합니다.", .fr: "Désactivé par défaut. Inclut votre vocabulaire dans les requêtes LLM."],
        "ai_usage_fmt": [.en: "Cumulative tokens: %d in · %d out", .zhHans: "累计消耗令牌：%d 输入 · %d 输出", .ja: "累計トークン：%d 入力 · %d 出力", .ko: "누적 토큰: 입력 %d · 출력 %d", .fr: "Jetons cumulés : %d entrée · %d sortie"],
        "cmd_title": [.en: "Voice Command Rewrite", .zhHans: "灵识指令 · 选中即改", .ja: "音声コマンド書き換え", .ko: "음성 명령 수정", .fr: "Réécriture vocale"],
        "cmd_tag": [.en: "✦ Highlight + Tab", .zhHans: "✦ 选中 + Tab", .ja: "✦ 選択 + Tab", .ko: "✦ 선택 + Tab", .fr: "✦ Sélection + Tab"],
        "cmd_step1": [.en: "1. Highlight any text in any app (Chrome, Cursor, WeChat, Mail…).", .zhHans: "① 在任意应用（浏览器、编辑器、微信、文档）中先选中一段文字。", .ja: "① 任意のアプリでテキストを選択します。", .ko: "① 아무 앱에서나 텍스트를 드래그해 선택합니다.", .fr: "① Sélectionnez un texte dans n'importe quelle app."],
        "cmd_step2": [.en: "2. Hold your hotkey, then tap Tab once — the capsule turns purple (✦ Command Mode).", .zhHans: "② 按住传音热键后，顺手轻按一下 Tab — 胶囊变为紫色「✦ 灵识指令」。", .ja: "② キーを長押ししたまま Tab を1回押すと紫色の指令モードになります。", .ko: "② 단축키를 누른 상태에서 Tab을 한 번 누르면 보라색 명령 모드로 전환됩니다.", .fr: "② Maintenez la touche puis appuyez sur Tab — la capsule devient violette."],
        "cmd_step3": [.en: "3. Speak your command (e.g. \"Translate to English\", \"Summarize in 3 bullets\") and release to replace in place.", .zhHans: "③ 说出要求（如「译为英文」「提炼三条要点」「改得更委婉」），松手即原地替换且不自动回车。", .ja: "③ 指示を話して離すと、Enter を押さずにその場で置換されます。", .ko: "③ 지시어를 말하고 손을 떼면 Enter 없이 그 자리에서 바로 교체됩니다.", .fr: "③ Dictez l'instruction et relâchez pour remplacer sur place sans Entrée."],
        "cmd_prereq": [.en: "Requires an AI API Key configured above (works even if daily AI Refinement is toggled off).", .zhHans: "前置：上方填好并保存大模型密钥即可使用（无需开启日常神识润色）。", .ja: "前提：上で LLM API キーを保存してください（日常補正オフでも利用可）。", .ko: "조건: 위에서 LLM API 키만 저장하면 일상 교정이 꺼져 있어도 작동합니다.", .fr: "Requis : une clé API IA enregistrée ci-dessus (même si l'affinage est désactivé)."],

        // Inbox Tab
        "inbox_eyebrow": [.en: "INBOX & CLIPBOARD", .zhHans: "传音符笺", .ja: "受信箱・履歴", .ko: "인박스·클립보드", .fr: "BOÎTE VOCALE"],
        "inbox_title": [.en: "Transcript Inbox", .zhHans: "传音符笺与剪贴板", .ja: "受信箱", .ko: "인박스", .fr: "Boîte vocale"],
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
        "seg_profile": [.en: "Voice Profile", .zhHans: "本机画像", .ja: "音声プロファイル", .ko: "음성 프로필", .fr: "Profil vocal"],
        "seg_perms": [.en: "Permissions & Updates", .zhHans: "权限与更新", .ja: "権限と更新", .ko: "권한·업데이트", .fr: "Système"],

        "ui_lang_label": [.en: "Interface Language", .zhHans: "界面语言", .ja: "表示言語", .ko: "인터페이스 언어", .fr: "Langue de l'interface"],
        "hotkey_eyebrow": [.en: "PUSH-TO-TALK KEY", .zhHans: "传音热键", .ja: "起動キー", .ko: "단축키", .fr: "TOUCHE DICTÉE"],
        "hotkey_globe": [.en: "Globe", .zhHans: "地球键", .ja: "地球", .ko: "지구본", .fr: "Globe"],
        "hotkey_custom": [.en: "Custom", .zhHans: "自定义", .ja: "カスタム", .ko: "사용자 지정", .fr: "Perso"],
        "hotkey_recording": [.en: "Press key (Esc cancel)…", .zhHans: "请按键（Esc 取消）…", .ja: "キーを押す (Esc 取消)…", .ko: "키 입력 (Esc 취소)…", .fr: "Appuyez (Échap annule)…"],
        "hotkey_tip": [
            .en: "Hold to speak · Double-tap for hands-free · Esc to cancel · Tab to rewrite. (External keyboards without Fn: use Right ⌥ or Custom.)",
            .zhHans: "长按说话 · 轻快双击免按连录 · Esc 取消 · 选中按 Tab 改写（无 Fn 外接键盘推荐 Right ⌥ 或自定义）。",
            .ja: "長押し録音 · 2回押し連続録音 · Esc 取消 · 選択中 Tab 改写（外付けキーボードは Right ⌥ 推奨）。",
            .ko: "길게 눌러 녹음 · 두 번 눌러 연속 녹음 · Esc 취소 · Tab 수정 (외장 키보드는 Right ⌥ 권장).",
            .fr: "Maintenir · Double-tap continu · Échap annule · Tab réécrit. (Clavier externe : Right ⌥ ou Perso.)"
        ],
        "delivery_eyebrow": [.en: "DELIVERY & BEHAVIOR", .zhHans: "落字与习惯", .ja: "入力と動作", .ko: "입력 및 동작", .fr: "INSERTION"],
        "pref_launch_login_t": [.en: "Launch at Login", .zhHans: "开机自动启动", .ja: "ログイン時に自動起動", .ko: "로그인 시 자동 실행", .fr: "Lancer à l'ouverture de session"],
        "pref_launch_login_s": [.en: "Starts Voice quietly in your menu bar when you sign in.", .zhHans: "登录 macOS 时静默驻留菜单栏，随时待命。", .ja: "macOS ログイン時にメニューバーへ静かに常駐します。", .ko: "macOS 로그인 시 메뉴 막대에 조용히 자동 실행됩니다.", .fr: "Démarre discrètement dans la barre des menus à la connexion."],
        "pref_auto_enter_t": [.en: "Auto-Press Enter", .zhHans: "松手自动回车", .ja: "貼り付け後自動 Enter", .ko: "입력 후 자동 Enter", .fr: "Entrée automatique"],
        "pref_auto_enter_s": [.en: "Presses Return automatically after pasting into external fields.", .zhHans: "外部输入框落字后自动发送回车。", .ja: "外部入力欄への貼り付け後に自動で Enter。", .ko: "외부 입력창 붙여넣기 후 자동으로 Enter 전송.", .fr: "Appuie sur Entrée après collage externe."],
        "pref_smart_app_t": [.en: "Smart Per-App Safety", .zhHans: "按应用防误发", .ja: "アプリ別安全制御", .ko: "앱별 자동 안전 제어", .fr: "Sécurité par app"],
        "pref_smart_app_s": [.en: "Skips Auto-Enter in Terminals, IDEs, and Docs; keeps instant send in Chat apps.", .zhHans: "终端、代码编辑器与文档自动关闭回车，聊天软件照常秒发。", .ja: "ターミナル・IDE・文書では自動 Enter を抑止。", .ko: "터미널·IDE·문서에서는 자동 Enter 차단, 채팅 앱만 즉시 전송.", .fr: "Désactive Entrée dans Terminal, IDE et éditeurs."],
        "pref_punct_t": [.en: "Smart Punctuation", .zhHans: "智能标点", .ja: "スマート句読点", .ko: "스마트 문장부호", .fr: "Ponctuation intelligente"],
        "pref_punct_s": [.en: "Adds natural punctuation when AI refinement is off (skipped in Terminals & IDEs).", .zhHans: "关闭神识润色时自动补全句末与停顿标点（终端与代码编辑器自动跳过）。", .ja: "AI 補正オフ時に自然な句読点を自動付与（ターミナル・IDE では除外）。", .ko: "AI 교정이 꺼져 있을 때 자연스러운 문장부호를 자동 추가(터미널·IDE 제외).", .fr: "Ajoute une ponctuation naturelle hors IA (ignoré dans Terminal/IDE)."],
        "pref_save_history_t": [.en: "Save Dictation History", .zhHans: "保存传音符笺历史", .ja: "文字起こし履歴を保存", .ko: "받아쓰기 기록 저장", .fr: "Enregistrer l'historique"],
        "pref_save_history_s": [.en: "Stores transcripts locally (owner-only 0600, excluded from Time Machine). Turn off for incognito mode.", .zhHans: "仅存于本机私密文件（0600 权限且排除时间机器备份）；关闭即进入无痕模式。", .ja: "ローカル専用ファイルに保存（0600・Time Machine 除外）。オフで履歴を残しません。", .ko: "로컬 전용 파일(0600, Time Machine 제외)에 저장합니다. 끄면 기록을 남기지 않습니다.", .fr: "Stockage local privé (0600, exclu de Time Machine). Désactivez pour le mode privé."],
        "pref_clip_t": [.en: "Capture System Clipboard History", .zhHans: "记录系统剪贴板历史", .ja: "システムクリップボードを記録", .ko: "시스템 클립보드 기록", .fr: "Historique du presse-papiers"],
        "pref_clip_s": [.en: "Saves prior non-concealed clipboard text before pasting (password managers are always skipped).", .zhHans: "粘贴前自动留存原有剪贴板文本至传音符笺（密码管理器隐私内容始终跳过）。", .ja: "貼り付け前のクリップボード履歴を保存（パスワード管理アプリは除外）。", .ko: "붙여넣기 전 기존 클립보드 텍스트를 보관합니다(비밀번호 관리자 항목 제외).", .fr: "Enregistre le presse-papiers avant collage (mots de passe toujours ignorés)."],
        "pref_draft_pad_t": [.en: "Show Draft Pad After Paste", .zhHans: "落字后弹出传音草稿框", .ja: "入力後にドラフトパッドを表示", .ko: "입력 후 임시 편집창 표시", .fr: "Afficher le bloc-notes après collage"],
        "pref_draft_pad_s": [.en: "Off by default (appears automatically if focus switches or paste fails).", .zhHans: "默认关闭（仅在切窗或粘贴失败时自动弹出兜底）；开启后每次落字均弹出。", .ja: "既定オフ（フォーカス変更や貼付失敗時は自動表示）。", .ko: "기본 꺼짐 (창 전환 또는 붙여넣기 실패 시에는 자동 표시).", .fr: "Désactivé par défaut (s'ouvre toujours en cas de changement de fenêtre)."],
        "pref_sound_t": [.en: "Subtle Sound Cues", .zhHans: "轻音提示", .ja: "操作音", .ko: "효과음", .fr: "Sons discrets"],
        "pref_sound_s": [.en: "Plays a soft tick on start and completion.", .zhHans: "启录与落字时轻响一声。", .ja: "開始と完了時に控えめな音を鳴らします。", .ko: "시작 및 완료 시 부드러운 알림음 재생.", .fr: "Son discret au début et à la fin."],

        "profile_eyebrow": [.en: "100% ON-DEVICE PROFILE", .zhHans: "本机专属记忆（绝不上传）", .ja: "ローカル音声プロファイル", .ko: "100% 로컬 음성 프로필", .fr: "PROFIL 100 % LOCAL"],
        "vocab_label": [.en: "Custom Vocabulary (comma-separated)", .zhHans: "常用词库（逗号分隔）", .ja: "カスタム語彙（カンマ区切り）", .ko: "사용자 어휘 (쉼표 구분)", .fr: "Vocabulaire personnalisé"],
        "learned_terms_label": [.en: "Auto-Learned Terms (click × to remove)", .zhHans: "自动习得词条（点击 × 移除）", .ja: "自動学習済み語彙（× で削除）", .ko: "자동 학습된 단어 (×로 제거)", .fr: "Termes appris (cliquez × pour retirer)"],
        "accent_label": [.en: "Accent / Dialect", .zhHans: "口音偏好", .ja: "アクセント", .ko: "억양 / 방언", .fr: "Accent"],
        "accent_standard": [.en: "Standard (Auto)", .zhHans: "标准普通话 / 通用", .ja: "標準（自動）", .ko: "표준 (자동)", .fr: "Standard (auto)"],
        "accent_zh-north": [.en: "Northern Mandarin (Beijing / Hebei)", .zhHans: "北方官话（京津冀）", .ja: "北方官話（北京・河北）", .ko: "북방 관화 (베이징·허베이)", .fr: "Mandarin du Nord (Pékin)"],
        "accent_zh-sd": [.en: "Shandong Mandarin (Qilu)", .zhHans: "山东口音（齐鲁）", .ja: "山東アクセント（斉魯）", .ko: "산둥 억양", .fr: "Accent du Shandong"],
        "accent_zh-ne": [.en: "Northeastern Mandarin", .zhHans: "东北官话", .ja: "東北官話", .ko: "동북 관화", .fr: "Mandarin du Nord-Est"],
        "accent_zh-ha": [.en: "Henan / Central Plains Mandarin", .zhHans: "中原官话（河南）", .ja: "中原官話（河南）", .ko: "중원 관화 (허난)", .fr: "Mandarin du Henan"],
        "accent_zh-nw": [.en: "Northwestern Mandarin (Shaanxi)", .zhHans: "西北官话（陕甘宁）", .ja: "西北官話（陝西）", .ko: "서북 관화 (산시)", .fr: "Mandarin du Nord-Ouest"],
        "accent_zh-sw": [.en: "Southwestern Mandarin (Sichuan / Chongqing)", .zhHans: "西南官话（川渝）", .ja: "西南官話（四川・重慶）", .ko: "서남 관화 (쓰촨·충칭)", .fr: "Mandarin du Sud-Ouest"],
        "accent_zh-hb": [.en: "Hunan / Hubei Mandarin", .zhHans: "湘鄂口音（两湖）", .ja: "湖南・湖北アクセント", .ko: "후난·후베이 억양", .fr: "Accent Hunan / Hubei"],
        "accent_zh-south": [.en: "Wu / Jiangzhe Mandarin", .zhHans: "江浙吴语口音", .ja: "江浙・呉語アクセント", .ko: "장저·우어 억양", .fr: "Accent Wu / Jiangzhe"],
        "accent_zh-yue": [.en: "Cantonese / Yue Accent", .zhHans: "粤语 / 两广口音", .ja: "広東語アクセント", .ko: "광둥어 억양", .fr: "Accent cantonais"],
        "accent_zh-min": [.en: "Minnan / Taiwanese Mandarin", .zhHans: "闽南 / 台湾国语", .ja: "閩南・台湾華語", .ko: "민난·대만 억양", .fr: "Mandarin taïwanais / Minnan"],
        "accent_en-US": [.en: "American English (US)", .zhHans: "美式英语 (US)", .ja: "アメリカ英語 (US)", .ko: "미국 영어 (US)", .fr: "Anglais américain (US)"],
        "accent_en-GB": [.en: "British English (UK)", .zhHans: "英式英语 (UK)", .ja: "イギリス英語 (UK)", .ko: "영국 영어 (UK)", .fr: "Anglais britannique (UK)"],
        "accent_en-AU": [.en: "Australian English (AU)", .zhHans: "澳式英语 (AU)", .ja: "オーストラリア英語 (AU)", .ko: "호주 영어 (AU)", .fr: "Anglais australien (AU)"],
        "accent_en-IN": [.en: "Indian / Singaporean English", .zhHans: "印度 / 新加坡英语", .ja: "インド・シンガポール英語", .ko: "인도·싱가포르 영어", .fr: "Anglais indien / singapourien"],
        "vp_title": [.en: "Speaker Voiceprint Filter", .zhHans: "本机声纹过滤旁人语音", .ja: "話者声紋フィルタ", .ko: "화자 성문 필터", .fr: "Filtre d'empreinte vocale"],
        "vp_sub": [.en: "Learns your voice locally after 3 dictations and drops background speakers.", .zhHans: "说满 3 次自动记下你的声纹，过滤背景旁人插话。", .ja: "3回の発話で声紋を学習し、周囲の割り込みを除外。", .ko: "3회 발화 후 성문을 학습해 주변 타인 음성을 제외합니다.", .fr: "Apprend votre voix en 3 dictées et écarte les voix parasites."],

        "perms_eyebrow": [.en: "MACOS PERMISSIONS", .zhHans: "系统权限", .ja: "システム権限", .ko: "시스템 권한", .fr: "AUTORISATIONS"],
        "perm_ax_t": [.en: "Accessibility", .zhHans: "辅助功能", .ja: "アクセシビリティ", .ko: "손쉬운 사용", .fr: "Accessibilité"],
        "perm_ax_s": [.en: "Global hotkey, paste, and selection reading.", .zhHans: "全局热键、粘贴落字与选区读取必需。", .ja: "ホットキー、貼り付け、選択取得に必須。", .ko: "전역 단축키, 붙여넣기 및 선택 읽기에 필수.", .fr: "Raccourci global, collage et lecture de sélection."],
        "perm_mic_t": [.en: "Microphone", .zhHans: "麦克风", .ja: "マイク", .ko: "마이크", .fr: "Microphone"],
        "perm_mic_s": [.en: "Capture your voice while holding the key.", .zhHans: "按住热键时采集人声。", .ja: "キー長押し中の音声収録に必須。", .ko: "단축키를 누르는 동안 음성 수집.", .fr: "Capture votre voix pendant la dictée."],
        "perm_sr_t": [.en: "Speech Recognition", .zhHans: "语音识别", .ja: "音声認識", .ko: "음성 인식", .fr: "Reconnaissance vocale"],
        "perm_sr_s": [.en: "Used for Apple Speech built-in recognition.", .zhHans: "系统自带语音引擎使用。", .ja: "Apple 音声認識で使用します。", .ko: "Apple 내장 음성 인식에 사용됩니다.", .fr: "Utilisé pour la Dictée Apple intégrée."],

        "check_updates_btn": [.en: "Check for Updates", .zhHans: "检查更新", .ja: "アップデート確認", .ko: "업데이트 확인", .fr: "Vérifier"],
        "checking_updates": [.en: "Checking GitHub…", .zhHans: "查探新版中…", .ja: "確認中…", .ko: "확인 중…", .fr: "Vérification…"],
        "up_to_date": [.en: "Up to date", .zhHans: "已是最新版本", .ja: "最新です", .ko: "최신 버전입니다", .fr: "À jour"],
        "open_release": [.en: "Download Update", .zhHans: "下载新版", .ja: "ダウンロード", .ko: "업데이트 다운로드", .fr: "Télécharger"],
        "btn_later": [.en: "Later", .zhHans: "稍后", .ja: "あとで", .ko: "나중에", .fr: "Plus tard"],
        "update_failed": [.en: "Unable to reach GitHub right now", .zhHans: "暂无法连接 GitHub，请稍后再试", .ja: "GitHub に接続できません", .ko: "GitHub에 연결할 수 없습니다", .fr: "Impossible de joindre GitHub"],
        "update_avail_title": [.en: "New Version Available", .zhHans: "发现新版本", .ja: "新しいバージョンがあります", .ko: "새 버전이 있습니다", .fr: "Nouvelle version disponible"],
        "update_sub": [.en: "Check GitHub Releases for new versions.", .zhHans: "从 GitHub Releases 检查最新安装包。", .ja: "GitHub Releases から最新版を確認。", .ko: "GitHub Releases에서 최신 버전을 확인합니다.", .fr: "Vérifier les nouvelles versions sur GitHub."],
        "update_ax_hint": [.en: "Tip: After replacing the app on macOS, if hotkeys pause, toggle Voice (JadeBamboo) off/on once in Accessibility.", .zhHans: "提示：若更新替换应用后热键暂未响应，请在「辅助功能」中重新勾选一次即可。", .ja: "ヒント：更新後にキーが反応しない場合は、アクセシビリティを再許可してください。", .ko: "팁: 업데이트 후 단축키가 멈추면 손쉬운 사용 권한을 껐다 켜주세요.", .fr: "Astuce : après mise à jour, réactivez Voice (JadeBamboo) dans Accessibilité si besoin."],
        "diag_eyebrow": [.en: "PRIVACY & DIAGNOSTICS", .zhHans: "数据主权与诊断", .ja: "プライバシーと診断", .ko: "개인정보 및 진단", .fr: "CONFIDENTIALITÉ & DIAGNOSTIC"]
    ]
}
