# Security Policy

## Supported Versions

Security fixes are backported to the latest `0.9.x` release line on macOS (`arm64`) and Windows (`x64`).

| Version | Supported |
| ------- | --------- |
| `0.9.x` | Yes       |
| `< 0.9` | No        |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report vulnerabilities privately via **GitHub Security Advisories** ("Security" → "Report a vulnerability" in this repository). Include:

- Affected platform(s) (`macOS` / `Windows` / `install.sh` / `site/`),
- Version and commit SHA (shown in **Preferences → Permissions & Updates** or **About**),
- Step-by-step reproduction and security impact assessment.

We aim to acknowledge reports within **72 hours** and publish a fix or mitigation guidance promptly.

## Security Design Summary

- **Local-first by default**: Speech audio is processed on-device unless the user explicitly configures a cloud ASR or LLM provider.
- **Credential & password protection**: Dictation and Voice Command Mode are blocked in macOS Secure Input fields, Windows UIA password controls, and known password managers.
- **Secret storage**: API keys are stored exclusively in macOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) or Windows DPAPI (`DataProtectionScope.CurrentUser`).
- **Transport & verification**: Remote endpoints require HTTPS (HTTP allowed only for loopback and RFC1918 private LAN IPs; cloud metadata `169.254.0.0/16` and `fe80::/10` are always blocked). Local Whisper models and `install.sh` release archives are SHA-256 verified fail-closed.
- **Code signing transparency**: Community builds are currently ad-hoc signed on macOS and unsigned on Windows. Always verify downloaded archives against the release's `SHA256SUMS.txt` and SLSA provenance attestation.
