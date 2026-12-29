<p align="center">
  <a href="README.md">English</a> |
  <a href="README.zh-CN.md">简体中文</a> |
  <a href="README.ja.md">日本語</a> |
  <a href="README.ko.md">한국어</a> |
  <strong>Français</strong>
</p>

# JadeBamboo · 传音符箓

Dictée vocale multilingue locale et confidentielle en mode appuyer-pour-parler pour **macOS 14+** (SwiftUI / AppKit) et **Windows 10/11** (.NET 8 WPF).

🌐 **Site officiel** : [https://voice.shameless.top/?lang=fr](https://voice.shameless.top/?lang=fr) · 📦 **Téléchargements** : [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) · 🔒 **Confidentialité** : [PRIVACY.md](PRIVACY.md)

Maintenez **`Fn`** sur macOS ou **`Ctrl droit`** sur Windows (raccourci personnalisable) pour dicter, observez l’onde sonore en temps réel dans la capsule flottante, puis relâchez pour insérer un texte ponctué et formaté dans n’importe quelle application.

---

## Fonctionnalités clés

- **Reconnaissance vocale locale et multi-moteurs** :
  - **Qwen3-ASR local (Apple Silicon MLX, macOS)** — installation en un clic avec démon local authentifié par jeton et mise en veille automatique après 5 min d’inactivité.
  - **3 modèles Whisper Q5 hors-ligne (`whisper.cpp`)** — `Large v3 Turbo Q5` (~547 Mo, recommandé), `Small Q5` (~190 Mo), `Large v3 Q5` (~1,08 Go), téléchargés avec vérification SHA-256 stricte (Hugging Face / ModelScope / HF-Mirror).
  - **Nœud GPU sur réseau local (LAN) et ASR cloud (BYOK optionnel)** — serveur privé RFC1918 (découverte Bonjour sur macOS) ou DashScope / SiliconFlow / Groq / OpenAI.
- **Traitement audio local et empreinte vocale** :
  - Capture PCM 16 kHz avec suppression DC, filtre passe-haut 80 Hz et contrôle automatique de gain (AGC). Sur macOS, le filtre d’empreinte vocale 18-D (optionnel) apprend votre voix localement après 3 dictées pour écarter les voix parasites.
- **Productivité, édition et protection** :
  - **Mode commande vocale (`Tab`, macOS)** : sélectionnez un texte, maintenez le raccourci, appuyez sur `Tab` et dictez une instruction (*« Traduis en anglais »*, *« Rends plus concis »*).
  - **Normalisation technique et ponctuation intelligente (5 langues)** : formate `100 MHz`, `2 GB`, `99.5%` tout en protégeant `5G`, URL et commandes CLI (ignoré automatiquement dans Terminal et IDE).
  - **Affinage IA conservateur (optionnel)** : délimiteurs XML `<transcript>` anti-injection, préservation des URL, nombres et négations, et cache LRU 0 ms.
  - **Protection des mots de passe et Entrée intelligente par app** : Entrée auto désactivée par défaut et bloquée dans Terminal, IDE et éditeurs de texte. Blocage strict sur les champs mot de passe (macOS Secure Input / Windows UIA `IsPassword`) et gestionnaires de mots de passe (1Password, Bitwarden, Trousseau).
  - **Empreinte légère** : ~35 Mo de RAM au repos, zéro télémétrie, fichiers locaux `0600` (macOS) ou chiffrés par DPAPI (Windows).

---

## Installation rapide

### macOS (Apple Silicon, une commande terminal)

```bash
curl -fsSL https://raw.githubusercontent.com/acshameless/JadeBamboo/main/install.sh | bash
```

Ou téléchargez `JadeBamboo-macOS.dmg` / `JadeBamboo-Windows-x64.zip` depuis [GitHub Releases](https://github.com/acshameless/JadeBamboo/releases/latest) et vérifiez `SHA256SUMS.txt`.

> **Note sur la signature** : les versions communautaires sont actuellement signées ad-hoc sur macOS (non notariées) et non signées sur Windows. Vérifiez toujours `SHA256SUMS.txt`, puis faites clic droit → **Ouvrir** sur macOS (ou **Informations complémentaires → Exécuter quand même** sur Windows). Après une mise à jour macOS, si le raccourci ne répond plus, exécutez `tccutil reset Accessibility com.voiceinput.app` puis réactivez l’accès dans **Accessibilité**.

## Compilation depuis les sources et désinstallation

```bash
# macOS
make build && make test
make install
bash uninstall.sh --purge   # Supprime l'application et toutes les données locales

# Windows (.NET 8 SDK)
pwsh -File windows/build.ps1
```

## Licence

MIT — voir [LICENSE](LICENSE), [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) et [PRIVACY.md](PRIVACY.md).
