# OVERDRIVE — Phase 3 Progress Tracker

**Engine Version:** `0.1.0-alpha.1` (`Mac17,2` / Apple M5 10c CPU + 10c GPU / 16 GB Unified Memory / macOS 26.7.2 Build `25G332`)
**Last Updated:** `2026-11-30T22:23:00+05:30`

## Completed Milestones
- [x] **Milestone 3.0 — Production Remediation & Filtered Power Overhead:**
  - `OD-P3-01`: `ConfigurationSnapshot.swift` + `BenchmarkComparator.swift` pre/post `UserSettings.json` SHA-256 & diff enforcement.
  - `OD-P3-02`: Independent `od_subquery_status_t` (`rusage_status`, `taskinfo_status`, `identity_status`) across C bridge and Swift telemetry.
  - `OD-P3-03`: Microsecond process start timestamp (`start_tvsec` + `start_tvusec`) across C bridge, `ProcessTelemetry`, `SamplingCoordinator`, and `GameDetector`.
  - `OD-P3-04`: `OSAllocatedUnfairLock`-synchronized signal handling in `OverdriveEntrypoint.swift` (exit code `130` verified).
  - `OD-P3-05`: `osBuild` (`kern.osversion` == `25G332`) validation guard across `CapabilityRegistry`, `CLICommands`, and `ExperimentalPowerProvider`.
  - `OD-P3-06`: Two-pass pre-subscription filtering of `IOReport` `Energy Model` (`CPU Energy(mJ)` + `GPU Energy(nJ)` only; 2 channels), lowering sustained 120s 1 Hz CPU overhead from `0.6504%` -> **`0.4768%` (`rusage`) / `0.3983%` (steady self)** of 1 core (`< 0.5%` target met, `0` missed deadlines).
  - Native Swift test suites: **43/43 tests passed** in both Debug (`0.743s`) and Release (`0.340s`).
- [x] **Milestone 3.1 — Experimental Infrastructure:**
  - `phase-3/harness/overdrive_experiment.py`: Trial state machine, manifest schemas, artifact discovery & SHA-256 preservation, monotonic boundary synchronization, trapezoidal Joule integration with active-load calibration gate, Mann-Whitney U, bootstrap CIs, Benjamini-Hochberg FDR, N-dimensional Pareto frontier.
  - Harness unit tests: **5/5 tests passed** (`0.006s`).
- [x] **Milestone 3.2 — Read-Only Hardware Preflight & Registry:**
  - Preflight verified: AC attached, Low Power Mode `0`, thermal `nominal`, `428.43 GB` free, Cyberpunk 2077 `installed_not_running`, baseline `UserSettings.json` hashed read-only.
  - Registered `E3-01` through `E3-06` in `phase-3/EXPERIMENT_REGISTRY.json`.

## Completed Experiments & Current Gate
- [x] **Experiment `E3-01` — Active-Load Power Cross-Validation (`CONDITIONAL PASS` via `E3-01_active_3d_r2`):**
  - `r1` (`E3-01_active_3d_r1`): Preserved untouched as `INCONCLUSIVE_NO_BENCHMARK_ARTIFACT`.
  - `r2` (`E3-01_active_3d_r2`): Offline recovery completed cleanly ([07_E3_01_RECOVERY_AND_VALIDATION_REPORT.md](reports/07_E3_01_RECOVERY_AND_VALIDATION_REPORT.md)). Verified FSR3 Frame Generation accounting (`3,060` rendered / `3,060` generated / `6,120` presented frames, `47.629` rendered FPS vs `95.259` presented FPS, `complete_verified`). Over the mtime-estimated `64.231 s` benchmark window (`99.98%` coverage, `window_is_estimate=true`, `window_uncertainty_s=1.2483 s`), both **CPU** (`+0.187%` energy, `0.879%` med abs error, `2.471%` p95) and **GPU** (`+0.202%` energy, `0.138%` med abs error, `0.604%` p95) passed **`CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD`**. Do not repeat `E3-01`.
- [x] **Pre-`E3-02` Remediation & Post-`r1` Workflow Hardening (`COMPLETE`):**
  - Strict FSR3 2x accounting guard in `BenchmarkStatistics.swift`: requires both supported `frameGenerationType == 1` and verified `'FSR3 Frame Generation (ms)'` column before classifying 2x accounting as verified.
  - Explicit estimate classification in `analyze_e3_01.py` & `run_benchmark_workflow.py`: marks mtime-derived benchmark windows (`window_source="estimated_from_file_mtime"`, `window_is_estimate=true`) and dependent `efficiency_metrics` (`estimate_classification="estimated_from_file_mtime_window"`) as estimates preserving uncertainty.
  - Structured CLI error handling (`resolve_overdrive_cli` / `run_overdrive_cli` in `overdrive_experiment.py`), canonical Swift JSONL `thermal.state` (`nominal`/`fair`/`serious`/`critical`) & `memory.pressure.level` / `low_power_mode` normalization, crash-safe post-processing (`_record_postprocess_exception`), `--resume` / `--recover-trial`, and skipping unnecessary cooldown after the final trial (`effective_cooldown_for_slot`).
- [x] **Experiment `E3-02` — Baseline Performance Characterization (`COMPLETE`, `3 / 3` valid trials):**
  - Report: [08_E3_02_BASELINE_CHARACTERIZATION_REPORT.md](reports/08_E3_02_BASELINE_CHARACTERIZATION_REPORT.md) | Summary: [e3-02_campaign_summary.json](experiments/E3-02/e3-02_campaign_summary.json).
  - Rendered Avg FPS: mean **`47.849`** (`47.744–47.957`), **`CV = 0.223%`** (noise floor **`0.445%`**).
  - Presentation Avg FPS (`fsr3_enabled_2x`): mean **`95.698`** (`95.489–95.915`), **`CV = 0.223%`** (noise floor **`0.445%`**).
  - 1% Low FPS (slowest 1% mean): mean **`36.106`** (`35.459–37.276`), **`CV = 2.813%`** (noise floor **`5.625%`**); P99 FT mean `26.074 ms` (`CV = 0.909%`, noise floor **`1.819%`**).
  - All 3 trials kept `UserSettings.json` immutable (`05abcb42...`), `thermal.state = nominal`, `0` missed deadlines, and observed `memory.pressure.level = warn` (`r1`,`r3` / `normal, warn` `r2`).
- [x] **Experiment `E3-03` — Background Contention & Session Readiness (`COMPLETE`, `2` valid trials + `1` preserved thermal abort):**
  - Report: [09_E3_03_SESSION_READINESS_REPORT.md](reports/09_E3_03_SESSION_READINESS_REPORT.md) | Comparison: [e3-03_vs_e3-02_comparison.json](experiments/E3-03/e3-03_vs_e3-02_comparison.json).
  - `r1` (`47.829` rendered / `95.657` presented FPS, `1% low 37.252`) & `r2` (`47.855` rendered / `95.709` presented FPS, `1% low 36.350`) completed cleanly; `r3` aborted safely at preflight (`thermal_not_nominal:fair`) and is preserved unmodified.
  - Compared to `E3-02` (`n=3`), no meaningful FPS or tail-latency degradation was apparent (`-0.015%` avg FPS vs `0.445%` floor; `+1.926%` 1% low vs `5.625%` floor; `-0.271%` P99 vs `1.819%` floor); background CPU stayed near `~6.6%–7.4%` median with zero `critical` memory pressure samples (`n=2` underpowered).
  - Architectural outcome: future **Session Readiness** in OVERDRIVE will be an evidence-based read-only advisory check (thermal, AC power, LPM, memory pressure/swap, sustained background CPU) — never a placebo RAM cleaner or auto-killer.
- [-] **Experiments `E3-04` (5-arm graphics matrix, 15 runs) & `E3-05` (20-min thermal soak):** **`DEFERRED`** *(never marked completed)* to avoid unnecessary academic scope expansion.
- [x] **Experiment `E3-06` — Exploratory FPS-Cap Pilot (`INCOMPLETE_POWER_INTERRUPTED`, Phase 3 Closed & Config Restored):**
  - Report: [11_E3_06_FPS_CAP_PILOT_AND_PHASE3_CLOSURE_REPORT.md](reports/11_E3_06_FPS_CAP_PILOT_AND_PHASE3_CLOSURE_REPORT.md) | Pilot JSON: [e3-06_pilot_comparison.json](experiments/E3-06/e3-06_pilot_comparison.json).
  - `uncapped_240_r1` (`COMPLETE`): `48.011` rendered / `96.022` presented FPS, `24.096 W` CPU+GPU mean (`6.936 W` CPU + `17.160 W` GPU, `1,566.25 J` estimated).
  - `cap_60_r1`: hit `InterruptedError [Errno 4]` (`EINTR`) at `os.listdir()` after `17.078 s` (`18` samples); benchmark artifacts (`benchmark_2026-11-30_22-11-02`) recovered offline as `complete_verified` (`fpsClamp=60`, `min_frame_time_ms=16.65 ms` = `60.06 FPS` hard rendered cap while presentation averaged `94.021 FPS`, `-2.08%`). Power comparison honestly withheld (`9.46%` coverage) -> classified `INCOMPLETE_POWER_INTERRUPTED`.
  - Remediated bounded `EINTR` retry handling across harness & workflow scripts (`run_with_eintr_retry`, cancellation-aware).
  - Original settings verified restored after Cyberpunk termination (`MaximumFPS_Value = 240`, `canonical_settings_sha256 = 05abcb42...`, `0` diffs vs original baseline).
- [x] **Phase 4 Readiness Contract Prepared:** [12_PHASE_4_READINESS_CONTRACT.md](reports/12_PHASE_4_READINESS_CONTRACT.md) defines universal multi-runtime support (Native macOS, Steam, Wine, CrossOver, Whisky, Emulators + Manual Picker + universal system telemetry & Session Readiness + game-specific adapters), followed by **Phase 5** Security Audit, **Phase 6** Native SwiftUI App, and **Phase 7** Standalone `.dmg` Installer. Ready to begin Phase 4 implementation.
