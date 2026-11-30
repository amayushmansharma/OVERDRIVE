# 21 — Final Engineering Verdict (Phase 1.5 Audit)

## Explicit Answers to the 17 Verdict Questions
1. **Correct Phase 1 claims:** Hardware/OS baseline (`A01`), SIP/Hardened Runtime/App Sandbox limits (`A01`, `E05`), `powermetrics` root requirement (`E10`), `ProcessInfo.thermalState` (`E09`), Cyberpunk `UserSettings.json` & `frames.csv` existence (`A05`), rejection of `purge` & real-time mutation.
2. **Overstated claims:** `IOReport` production readiness without unit/calibration checks (`A03`), `MTL_HUD_LOGGING_ENABLED` readiness on Mac App Store Cyberpunk without live test (`08_FPS`), `IOHID` `143` services (`A04`).
3. **Incorrect / Unverified claims:** Low Power Mode *"30–50% perf cap"* (zero evidence), `IOHID` `PMU tdie*` usable as CPU/GPU °C (`A04`), conflating `SIGTERM` with `SIGSTOP` (`15_OPTIMIZATION`).
4. **Independently reproduced:** Hardware/OS (`A01`), System + 10-core CPU + VM/swap + `0.0003%` overhead (`A02`), `IOReport` `mJ`/`nJ` channels (`A03`), `IOHID` 47 temp sensors & 0 fan `ioreg` lines (`A04`), full 3,163-frame Cyberpunk cross-validation (`A05`), 10/10 parser tests (`A06`), 63-app `NSWorkspace`+`libproc` detection (`A07`).
5. **CPU power reliable?** **Not yet calibrated.** Readable (`0.345 W` idle, `A03`), but requires user-approved `sudo powermetrics` cross-check.
6. **GPU power reliable?** **Not yet calibrated.** Readable (`0.646 W` idle, `A03`), requires `sudo powermetrics` cross-check.
7. **Actual M5 temperatures?** **No.** `PMU tdie*` sensors cannot be mapped to CPU/GPU without private die maps, and invalid sentinels (`-9201.14°C`) exist (`A04`).
8. **Live Cyberpunk FPS programmatic?** **Unverified (`BLOCKED — USER APPROVAL REQUIRED`).** Must test `MTL_HUD_LOGGING_ENABLED=1` on MAS Cyberpunk.
9. **Complete Cyberpunk benchmarks parsed accurately?** **Yes** (`A05`: all 3,163 frames, `avg_fps` matches `summary.json` to `0.0064 FPS`; `minFps`/`maxFps` discrepancy documented).
10. **Safe game config integration?** **Yes (design only)**—via closed-game guard, atomic write, and SHA-256 backup (`11_GAME_CONFIGURATION_AUDIT.md`).
11. **Actual monitoring overhead:** `0.0003%` CPU, `1.52 MB` `phys_footprint`, `89.5 µs` latency at 1 Hz (`A02`).
12. **Private interfaces to avoid in MVP:** `IOHIDEventSystemClient` °C, `AppleSMC` fan/temp keys, `pmgr` DVFS tables, `task_for_pid`.
13. **Features removed from initial scope:** CPU/GPU °C, Fan RPM, CPU/GPU MHz, universal live FPS, real-time adaptive quality mutation, GUI/dashboard.
14. **Features remaining technically justified:** Headless Swift telemetry (`host_statistics64`, `host_processor_info`, `libproc`, `thermalState`, `IOReport` once calibrated), game detection, Cyberpunk benchmark parser & Energy-per-Frame analysis, recommendation-only / safe pre-launch profile manager.
15. **Strongest realistic differentiator:** Reproducible **Performance-per-Watt / Energy-per-Frame** benchmarking + safe game-specific config management on Apple Silicon.
16. **What remains blocked:** `sudo powermetrics` calibration (`A-08`) and live Cyberpunk `MTL_HUD_LOGGING_ENABLED=1` check (`A-09`).
17. **Should Phase 2 begin?** **YES, CONDITIONALLY.**

## Final Verdict: **CONDITIONAL GO**
Phase 2 may proceed **only** under `20_PHASE_2_ENGINEERING_CONTRACT.md` **and** subject to:
1. Executing `22_PENDING_USER_APPROVALS.md` (`A-08` `powermetrics` calibration & `A-09` live Cyberpunk Metal HUD check) as Phase 2 Milestone 0 before enabling `IOReport` Watts or live HUD parsing.
2. Keeping CPU/GPU °C, Fan RPM, and MHz excluded/unsupported unless calibrated evidence is added.
3. Maintaining strict headless CLI scope until all unit and integration gates pass.
