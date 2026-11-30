# 19 — Corrected Claim & Evidence Register

| Claim ID | Phase 1 Claim Summary | Audit Verdict | Evidence & Correction |
| :--- | :--- | :--- | :--- |
| **C-01** | `Mac17,2`, Apple M5 `T8142`, 4S+6E, 10 GPU, 16 GB, macOS 26.7.2 | **VERIFIED** | Confirmed in `A01` (`EXIT=0`). |
| **C-02** | Metal 4, RT, `12124 MB` budget, `timestamp` counterSet only | **VERIFIED** | Confirmed in `E09`. |
| **C-03** | `powermetrics` requires `sudo` | **VERIFIED** | Confirmed in `E10`. |
| **C-04** | `IOReport` works sudoless and provides CPU/GPU power | **PARTIALLY VERIFIED** | `A03` verified `mJ`/`nJ` units & plausible idle values (`0.345 W` CPU, `0.646 W` GPU), but `powermetrics` cross-check is **REQUIRES USER APPROVAL TO VERIFY**. |
| **C-05** | `ProcessInfo.thermalState` & `isLowPowerModeEnabled` are public/zero-priv | **VERIFIED** | Confirmed in `E09`. |
| **C-06** | `libproc` reads user PIDs non-root, fails `EPERM` on PID 1 | **VERIFIED** | Confirmed in `E09`, `A02`, `A07`. |
| **C-07** | Universal external FPS hooking is blocked on SIP-enabled macOS | **VERIFIED** | Confirmed in `A01`, `E05`. |
| **C-08** | `MTL_HUD_LOGGING_ENABLED=1` logs `metal-HUD:` to `OSLog` | **DOCUMENTED BUT NOT LOCALLY VERIFIED** | Requires user-approved Cyberpunk launch (`22_PENDING_USER_APPROVALS.md`). |
| **C-09** | Cyberpunk `frames.csv` + `summary.json` + `UserSettings.json` | **VERIFIED (with correction)** | `A05` verified all `3163` frames, but uncovered `summary.minFps` (`34.34`) != `1000/max_ft` (`24.18`). |
| **C-10** | `IOHIDEventSystemClient` exposes 143 services / temp sensors | **INCORRECT (overstated)** | `A04` found `47` temp services with invalid `-9201.14°C`, constant `tcal`, and unmapped `PMU tdie*` diodes. Rejected for CPU/GPU °C. |
| **C-11** | `Whisky` archived; `Sikarugir` & `CrossOver` active | **VERIFIED** | Confirmed via repo survey (`13_OPEN_SOURCE_CODE_AUDIT.md`). |
| **C-12** | `xctrace` requires full Xcode | **VERIFIED** | Confirmed in `E12`, `A01`. |
| **C-13 (New)** | Low Power Mode causes *"30–50% perf cap"* (`06_OPTIMIZATION_MECHANISMS.md`) | **INSUFFICIENT EVIDENCE / REJECTED** | Zero local evidence; removed from Phase 2 claims. |
| **C-14 (New)** | `host_processor_info` per-core CPU & `<0.5%` overhead | **VERIFIED** | `A02` verified 10-core `host_processor_info` and measured `0.0003%` CPU @ 1 Hz (`1.52 MB` footprint). |
