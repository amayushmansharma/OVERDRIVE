# 00 — Independent Audit Executive Summary

**Audit Date:** 2026-11-30  
**Target Hardware:** `Mac17,2` (MacBook Pro 14-inch, Apple M5 `T8142`, 4 Super + 6 Efficiency CPU cores, 10 GPU cores, 16 GB Unified Memory, macOS 26.7.2 `25G332`)  
**Scope:** Independent verification, reproduction, and correction of Phase 1 (`OVERDRIVE/research/`). All original Phase 1 files have been preserved untouched.

---

## 1. Summary of Independent Audit Findings

### What Phase 1 Got Right
- Hardware/OS identification (`Mac17,2`, Apple M5, 4 Super + 6 Efficiency, 10-core GPU, Metal 4, `12124 MB` Metal budget, macOS 26.7.2, SIP/Gatekeeper enabled, Command Line Tools only).
- `powermetrics` requires `sudo`; `libIOReport.dylib` is accessible without root (`A03`).
- `ProcessInfo.thermalState`, `host_statistics64`, `sysctl`, and `libproc` (for user-owned PIDs) work without root (`A01`, `A02`).
- Universal external FPS hooking on SIP-enabled macOS is not feasible; Cyberpunk 2077 Mac App Store `frames.csv`, `summary.json`, and `UserSettings.json` exist in its container (`A05`).

### Critical Corrections & Gaps Uncovered by Audit
1. **Concern A (`IOReport` Units & Calibration):** Phase 1 proved `IOReport` subscription worked (`E11`), **not** that it produced Watts. Our `A03` probe verified that `IOReportChannelGetUnitLabel` returns explicit units (`mJ`, `nJ`, `uJ`, `24Mticks`, `us`) and plausible idle values (`CPU Energy = 348 mJ` / `0.345 W`, `GPU Energy = 652.77 mJ` / `0.646 W`), **but** cross-validation against `sudo powermetrics` remains **BLOCKED — USER APPROVAL REQUIRED**. Furthermore, `CPU Stats` reports voltage states (`V0P7`, `V0P18`) in `24Mticks`, **not** MHz frequency directly.
2. **Concern B (`IOHIDEventSystemClient` Sensors):** Phase 1 cited `143` unfiltered HID services (`E13`). Our filtered temperature probe (`A04`) found `47` temperature services, including invalid sentinels (`PMU tdev1 = -9201.14°C`), calibration constants (`PMU tcal = 51.82°C`), `NULL` events, and **unidentified** `PMU tdie*` sensors that **cannot** be mapped to CPU vs. GPU die without Apple's private die map.
3. **Concern C (Monitoring Overhead):** Phase 1 guessed `<0.5%` CPU without measuring. Our compiled Swift probe (`A02`) measured `0.0003%` CPU (`89.5 µs` sample latency, `1.52 MB` `phys_footprint`) at 1000 ms intervals and `0.0011%` CPU (`1.42 MB` footprint) at 250 ms.
4. **Concern E (Open-Source Commit Traceability):** Phase 1 lacked exact source-code module/symbol analysis and conflated `macmon`'s `IOReport` decoding with out-of-the-box M5 calibration.
5. **Concern F (Low Power Mode):** Phase 1 (`06_OPTIMIZATION_MECHANISMS.md`) claimed Low Power Mode causes an *"accidental 30–50% perf cap"* with **zero local evidence**. Rejected as unverified quantitative claim.
6. **Concern G (Process Suspension vs. Termination):** Phase 1 conflated quitting (`SIGTERM`), pausing (`SIGSTOP`/`SIGCONT`), and throttling (`taskpolicy -b`). Corrected in `15_OPTIMIZATION_MECHANISM_AUDIT.md`.
7. **Concern I (Cyberpunk Benchmark Completeness & `minFps`/`maxFps` Discrepancy):** Phase 1 only inspected `head -n 60` of `frames.csv`. Our full-file cross-validation (`A05`) confirmed all `3,163` frames (`64.241450 s`), matching `summary.json` `averageFps` to `0.0064 FPS`, **but** revealed `summary.json` `minFps` (`34.34`) and `maxFps` (`79.94`) differ sharply from raw single-frame reciprocals (`24.18` and `143.68 FPS`), proving Cyberpunk uses a rolling window or outlier filter.

---

## 2. Hard Acceptance Gates Summary

| Gate | Status | Justification |
| :--- | :--- | :--- |
| **Gate A — Hardware Telemetry** | **PASS** | System CPU, per-core CPU (`A02`), user-PID CPU/memory (`A02`), VM/swap/pressure (`A02`, `A02b`), and `ProcessInfo.thermalState` independently verified. |
| **Gate B — Power Telemetry** | **CONDITIONAL PASS** | `IOReport` `Energy Model` (`mJ`/`nJ`) verified readable non-root (`A03`), but `powermetrics` cross-check requires user approval (`22_PENDING_USER_APPROVALS.md`). Exclude uncalibrated Watts or label `EXPERIMENTAL` until calibrated. |
| **Gate C — Temperature Telemetry** | **FAIL (for CPU/GPU °C); PASS (for `thermalState`)** | `IOHID` `PMU tdie*` sensors cannot be mapped to CPU vs. GPU (`A04`); exclude °C from production MVP and use `ProcessInfo.thermalState` only. |
| **Gate D — Gaming Performance** | **PASS (Post-Benchmark); BLOCKED (Live HUD)** | Cyberpunk `frames.csv` + `summary.json` parser verified (`A05`); live `MTL_HUD_LOGGING_ENABLED=1` requires user-approved game launch (`22_PENDING_USER_APPROVALS.md`). |
| **Gate E — Benchmark Correctness** | **PASS** | 10/10 synthetic unit tests pass (`A06`), rejecting NaN/Inf/negative/zero/truncated/out-of-order inputs. |
| **Gate F — Security** | **PASS** | Operates with SIP & Gatekeeper enabled (`A01`); zero code injection or kexts. |
| **Gate G — Overhead** | **PASS** | Measured `0.0003%` CPU and `1.52 MB` `phys_footprint` at 1 Hz (`A02`). |
| **Gate H — Evidence Integrity** | **PASS** | All audit claims traced to SHA-256-hashed evidence (`A01`–`A07`). |
| **Gate I — Differentiation** | **PASS** | Combines sudoless telemetry + game-specific benchmark/config adapters + Energy-per-Frame analysis. |

---

## 3. Final Verdict: **CONDITIONAL GO**
Phase 2 may proceed **strictly as a headless Swift CLI** (`20_PHASE_2_ENGINEERING_CONTRACT.md`) **only** under the conditions in `21_FINAL_GO_NO_GO_VERDICT.md` (excluding CPU/GPU °C sensors, excluding unverified Low Power Mode percentages, and treating `IOReport` power as `EXPERIMENTAL` until the user-approved `powermetrics` calibration in `22_PENDING_USER_APPROVALS.md` passes).
