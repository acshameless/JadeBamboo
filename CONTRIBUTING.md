# Contributing to JadeBamboo

Thank you for your interest in contributing to **JadeBamboo (传音符箓)**!

## Development Setup

### macOS (Apple Silicon / macOS 14.0+)
- Requires Xcode 15.4+ or Swift 5.9+ toolchain.
- Run unit tests: `swift test --parallel`
- Build & sign local app bundle: `make build`
- Build & launch locally: `make run`
- Install to `/Applications`: `make install`

### Windows (Windows 10/11, .NET 8 SDK)
- Requires `.NET 8.0 SDK` (pinned in `global.json`).
- Run xUnit test suite: `dotnet test windows/Tests/JadeBamboo.Windows.Tests.csproj -c Release`
- Build & publish single-file EXE: `pwsh -File windows/build.ps1`

### Website (`site/`)
- Preview locally: `python3 -m http.server 8788 -d site`
- Ensure every `data-i18n` and `data-i18n-aria` key is present in all 5 languages (`zh`, `en`, `ja`, `ko`, `fr`).

## Engineering & Review Guidelines

1. **Local-first & Privacy**: Never send audio, transcripts, clipboard content, or voice profiles off-device without explicit user opt-in. Always preserve password-box and credential-manager guards.
2. **Cross-platform Parity**: When modifying text processing (`UnitNormalizer`, `SmartPunctuator`, `LLMRefiner`), security rules (`AppProfileRuleEngine` / `AppProfileGuard`, `ValidateEndpoint`), or audio DSP (`EnhanceSpeechForASR`), update both macOS (`Sources/VoiceInputCore/`) and Windows (`windows/`) together.
3. **Zero Mixed-Language UI Copy**: Add every new macOS UI string to `AppStrings.swift` across all 5 languages (`en`, `zhHans`, `ja`, `ko`, `fr`) with matching format specifiers. Run `LocalizationAndBundleTests` to verify 100% parity.
4. **Tests Required**: Every bug fix or feature must include unit tests covering the new behavior and edge cases.
5. **No Secrets in Git**: Never commit API keys, `.wrangler/`, `.cloudflare/`, or real user audio/transcripts.

## Pull Request Checklist

- [ ] `swift test --parallel` passes on macOS (or `dotnet test` passes on Windows).
- [ ] `sh -n install.sh && bash -n install.sh` passes if scripts were touched.
- [ ] All 5 UI languages updated if user-facing strings changed.
- [ ] `CHANGELOG.md` updated for user-visible changes.
- [ ] Privacy / security invariants preserved (see `PRIVACY.md` and `.github/SECURITY.md`).
