# JadeBamboo V2.0 Architecture Research Archive

> **Archival Notice (Updated December 2026)**: The research documents in this directory were written as a **point-in-time design baseline** prior to the `v0.9.1+` security, stability, and cross-platform overhaul. Several items originally flagged as missing in `CURRENT_RISKS.md` and `CURRENT_CODE_AUDIT.md` have **already been implemented** in `v0.9.x` (see the status ledger below).

## Implementation Status Ledger (`v0.9.x` vs. V2.0)

| Original Risk / Proposal | Current Status | Where Implemented |
|---|---|---|
| **R-01**: Password box & credential manager blocking | ✅ **Implemented (macOS + Windows)** | `DictationSessionController.swift` (Secure Input + AX + Tab Command Mode guard); `windows/Services/TextInjector.cs` (UIA `IsPassword` + fail-closed credential guard) |
| **R-03**: `TranscriptStateManager` (Partial/Stable/Final) | ✅ **Implemented (macOS)** | `Sources/VoiceInputCore/Services/TranscriptStateManager.swift` |
| **R-04**: Windows multi-format clipboard, UIA, DSP & xUnit tests | ✅ **Implemented (Windows)** | `windows/Services/{TextInjector,AudioCaptureService,AppProfileGuard,UpdateChecker}.cs`, `windows/Tests/WindowsTests.cs` |
| **R-07**: Deterministic unit normalization & literal/negation/number protection | ✅ **Implemented (macOS + Windows)** | `UnitNormalizer.{swift,cs}`, `LLMRefiner.{swift,cs}` (3 conservation invariants + XML delimiters) |
| **R-08**: Transient/Concealed pasteboard markers | ✅ **Implemented (macOS + Windows)** | `TextInjector.swift` (`org.nspasteboard.TransientType`/`ConcealedType`); `TextInjector.cs` (`ExcludeClipboardContentFromMonitorProcessing`) |
| **R-09**: 120s audio cap notification | ✅ **Implemented (macOS + Windows)** | `FastPCMAudioRecorder.swift` & `AudioCaptureService.cs` (110s warning + 120s cap notice) |
| **R-02 / R-05 / R-06 / R-10**: Native incremental streaming ONNX/sherpa-onnx, Silero VAD ONNX, cooperative mid-decode cancel, bundled zero-dependency Windows CPU streaming runtime | 🗓️ **Planned for V2.0** | Tracked in `TARGET_ARCHITECTURE.md`, `BENCHMARK_PLAN.md`, and `IMPLEMENTATION_PLAN.md` |

## Reading Order

1. `V2_ACTION_ROADMAP.md` — concise summary of V2.0 priorities.
2. `TARGET_ARCHITECTURE.md` & `ASR_MODEL_COMPARISON.md` — unified streaming provider architecture and model trade-offs.
3. `BENCHMARK_PLAN.md` & `BENCHMARK_REPORT.md` — reproducible hardware evaluation harness (note: real hardware benchmark numbers remain to be filled during Phase 2 execution).
4. `SECURITY_AND_PRIVACY.md` — complements the live user-facing [PRIVACY.md](../../PRIVACY.md).
