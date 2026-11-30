# Profile Advisor & Consumer Preset Report

**Implementation:** `Sources/OverdriveIntelligence/Profiles/ProfileAdvisor.swift`.

## 1. Profile Catalog (`ConsumerProfileKind`)
All four user-facing profiles carry explicit `evidenceStatus` and honest `disclosure` strings conditioned on whether the selected game has a verified adapter (`cyberpunk2077`) or falls back to universal monitoring:

| Profile | Unadapted / Universal Game | Cyberpunk 2077 Verified Adapter |
| :--- | :--- | :--- |
| **Silent** | `advisoryOnly` — monitoring active, no auto config writes | `experimental` — discloses E3-06 60 FPS cap only capped base rendered frames (`min 16.65 ms`); full-run power savings remain unverified |
| **Balanced** | `advisoryOnly` — universal monitoring & readiness active | `verifiedAdapter` — preserves E3-02 baseline (`~47.85 rendered / ~95.70 presentation FPS` at `1800x1125`, `MetalFX Auto`, `FSR3 FG`) |
| **Performance** | `advisoryOnly` — settings stay under user control | `verifiedAdapter` — discloses 2:1 FSR3 Frame Generation vs base render latency & thermal sensitivity |
| **Custom** | `unavailable` — custom config writes disabled | `verifiedAdapter` — full snapshot, diff, backup, and verified restoration |

## 2. Recommendation Model & Truthfulness Rules (`OptimizationRecommendation`)
Each recommendation declares `applicableHardware`, `applicableOSEnvironment`, `evidenceReferences`, `confidence` (`verifiedEvidence`, `pilotObservational`, `advisoryOnly`, `unsupported`), `safetyRestrictions`, `requiresUserApproval`, `isReversible`, and `automaticApplicationSupported`.
- `system.disable_low_power_mode` (when active): `advisoryOnly`, `automaticApplicationSupported: false`.
- `thermal.reduce_workload` (on `serious` or `critical`): `verifiedEvidence`, references `E3-03_r3_thermal_gate`, never overrides macOS thermal management.
- `cyberpunk2077.fsr3_framegen_disclosure`: `verifiedEvidence` on `Mac17,2` / `25G332` (downgraded to `pilotObservational` on untested hosts), strictly discloses 2:1 rendered vs presented accounting.
- `cyberpunk2077.fps_cap_60_experimental`: explicitly stays `pilotObservational` citing `E3-06_cap_60_r1_benchmark_only` and states CPU+GPU energy savings remain **UNVERIFIED** due to `9.46%` interrupted capped power coverage.
- `universal.monitoring_only_disclosure`: emitted cleanly for unadapted titles (`confidence: .unsupported`, `requiresUserApproval: false`), explicitly stating live FPS and settings edits are disabled.
