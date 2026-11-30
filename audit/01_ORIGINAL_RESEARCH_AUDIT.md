# 01 — Audit of Original Phase 1 Research Documents

This document audits every Phase 1 research file (`OVERDRIVE/research/00_*` through `18_*` and `SOURCES.md`) against independent evidence (`A01`–`A07`).

| Phase 1 Document | Audit Classification | Key Findings, Overstatements & Corrections |
| :--- | :--- | :--- |
| `00_EXECUTIVE_SUMMARY.md` | **PARTIALLY VERIFIED** | Verdict (`CONDITIONAL GO`) is sound, but overstated `IOReport` readiness (unit reading & `powermetrics` calibration were not yet done) and listed `IOHID` temperatures as merely "unmapped" without noting sentinel `-9201.14°C` and `tcal` values (`A04`). |
| `01_HARDWARE_ENVIRONMENT.md` | **VERIFIED** | Independently reproduced in `A01`: `Mac17,2`, Apple M5 `T8142`, 4 Super + 6 Efficiency cores, 10 GPU cores, 16 GB, macOS 26.7.2 (`25G332`), SDK `26.5`, SIP/Gatekeeper enabled. |
| `02_APPLE_SILICON_ARCHITECTURE.md` | **VERIFIED** | Heterogeneous 4S+6E topology, 16 KB pages, `12124 MB` Metal budget, and absence of public core-pinning APIs are accurate. |
| `03_MACOS_API_RESEARCH.md` | **PARTIALLY VERIFIED** | Correctly identified `ProcessInfo`, `host_statistics64`, `libproc`, `sysctl`, `IOReport`. Overstated `OSLog` `metal-HUD:` as "High — FPS Log Ingestion" without verifying whether Mac App Store sandboxing strips `--env` flags. |
| `04_TELEMETRY_FEASIBILITY.md` | **PARTIALLY VERIFIED** | Marked per-core CPU as `DOCUMENTED — NOT LOCALLY VERIFIED` (now **VERIFIED** in `A02`). Incorrectly marked `IOReport` CPU/GPU power as `Medium`/`High` production suitability before checking units (`mJ`/`nJ`) or calibrating against `powermetrics`. |
| `05_FPS_MEASUREMENT.md` | **PARTIALLY VERIFIED** | Correctly rejected `ScreenCaptureKit` and `CGDisplay` refresh rate as FPS proxies. Live `MTL_HUD_LOGGING_ENABLED=1` on Cyberpunk 2077 remains **DOCUMENTED BUT NOT LOCALLY VERIFIED** (requires user approval to launch game). |
| `06_OPTIMIZATION_MECHANISMS.md` | **INSUFFICIENT EVIDENCE / INCORRECT (in part)** | **INCORRECT/UNVERIFIED:** Claimed Low Power Mode causes *"accidental 30–50% perf cap"* without local benchmark evidence (Concern F). **CONFUSED:** Grouped `SIGTERM` (termination) with "suspension" (`SIGSTOP`/`SIGCONT` vs `taskpolicy -b`, Concern G). Correctly rejected `purge` and `sysctl` cargo-culting. |
| `07_SECURITY_RESTRICTIONS.md` | **VERIFIED** | Accurate analysis of SIP, SSV, Hardened Runtime, App Sandbox, TCC, and `root` boundaries. |
| `08_COMPATIBILITY_LAYERS.md` | **DOCUMENTED BUT NOT LOCALLY VERIFIED** | Accurate ecosystem summary (`Whisky` archived Apr 2025, `Sikarugir` active), though no Wine/CrossOver/Sikarugir bottles exist locally to test (`E02`). |
| `09_OPEN_SOURCE_ANALYSIS.md` | **PARTIALLY VERIFIED** | Licenses and languages match, but lacked commit-level/symbol-level source citations (remediated in `13_OPEN_SOURCE_CODE_AUDIT.md`). |
| `10_COMPETITIVE_GAP_ANALYSIS.md` | **VERIFIED** | Accurate positioning: monitors (`macmon`, `Stats`) lack game/benchmark/config intelligence; wrappers lack telemetry. |
| `11_ADAPTIVE_GAMING_FEASIBILITY.md` | **VERIFIED** | Correctly rejected universal real-time mid-gameplay adaptation in favor of between-session profile recommendations. |
| `12_CYBERPUNK_CASE_STUDY.md` | **PARTIALLY VERIFIED** | File paths and schemas verified, but Phase 1 only inspected `head -n 60` of `frames.csv` (Concern I) and did not cross-validate `minFps`/`maxFps` discrepancies (`A05`). |
| `13_BENCHMARK_METHODOLOGY.md` | **PARTIALLY VERIFIED** | Good foundation, but needed explicit separation of 4 experimental categories and strict time-interval synchronization for Energy-per-Frame (`17_REVISED_BENCHMARK_METHODOLOGY.md`). |
| `14_TECHNOLOGY_STACK.md` | **VERIFIED** | Swift 6 + thin C shim (zero external deps for Phase 2) is strongly justified by `A01` and `A02` (`0.0003%` CPU overhead). |
| `15_PROPOSED_ARCHITECTURE.md` | **PARTIALLY VERIFIED** | Sound modular layout, but must explicitly exclude `IOHID` °C sensors and mark `IOReport` Watts `EXPERIMENTAL` until calibrated. |
| `16_RISKS_AND_LIMITATIONS.md` | **VERIFIED** | Accurately captures `IOReport` stability, MAS sandboxing, and system-wide power attribution noise. |
| `17_PHASE_2_IMPLEMENTATION_PLAN.md` | **PARTIALLY VERIFIED** | Milestone 0 rightly gated on `powermetrics` and `MTL_HUD` live checks; refined into a strict engineering contract in `20_PHASE_2_ENGINEERING_CONTRACT.md`. |
| `18_CLAIM_EVIDENCE_REGISTER.md` | **PARTIALLY VERIFIED** | Contained 12 claims; updated and expanded with audit classifications in `19_CORRECTED_CLAIM_EVIDENCE_REGISTER.md`. |
| `SOURCES.md` | **PARTIALLY VERIFIED** | Missing SHA-256 hashes for evidence files and exact source-file paths for OSS repos (remediated in `audit/SOURCES.md`). |
