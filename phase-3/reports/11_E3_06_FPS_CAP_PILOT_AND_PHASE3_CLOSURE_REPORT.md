# OVERDRIVE Phase 3 — Experiment E3-06 Pilot & Phase 3 Closure Report

**Date:** `2026-11-30`
**Experiment E3-06 Status:** **`INCOMPLETE_POWER_INTERRUPTED`** *(Baseline `uncapped_240_r1` = `COMPLETE`; Capped `cap_60_r1` = benchmark artifacts recovered `complete_verified`, power telemetry `INVALIDATED` at `9.46%` coverage due to `EINTR` at `os.listdir()`; NO new benchmark cycle requested)*
**Phase 3 Overall Status:** **`CLOSED / READY FOR PHASE 4 TRANSITION`** *(with `E3-04` and `E3-05` explicitly documented as `DEFERRED`)*

---

## 1. E3-06 Two-Run Exploratory Pilot Results & Offline Recovery

### 1.1 Root Cause of `E3-06_cap_60_r1` Interruption & Recovery Verdict
- During `cap_60_r1`, `snapshot_benchmark_inventory()` raised `InterruptedError [Errno 4]` at `os.listdir()` at `2026-11-30T16:41:31.765Z` (`17.078 s`, `18` JSONL samples). The telemetry collector exited cleanly (zero orphan processes remained).
- Cyberpunk 2077 continued running in the background and finished the benchmark cleanly at `16:42:29.420Z` in `benchmark_2026-11-30_22-11-02/` (`frames.csv` + `summary.json`).
- **Offline Recovery & Integrity Verification:**
  - All original `raw/` files in `E3-06_cap_60_r1` were preserved unmodified (SHA-256 verified before == after).
  - `benchmark_2026-11-30_22-11-02/{frames.csv, summary.json}` and unchanged live `UserSettings.json` (identical SHA-256 `ea1fa111...` and exact `st_mtime = 1796056855.409` matching `UserSettings.pre.json`) were preserved cleanly into `raw/`.
  - `overdrive bench parse` verified `cap_60_r1` benchmark data as **`complete_verified`**.
  - Because `cap_60_r1` telemetry covers only **`7` in-window samples (`9.46%` coverage / `6.08 s` of `64.22 s`)**, full-run `cap_60` power/energy is **WITHHELD** (never extrapolated from partial telemetry) and `E3-06` is classified as **`INCOMPLETE_POWER_INTERRUPTED`**.

### 1.2 Single-Factor Isolation & Limiter Verification
Generated reproducibly by [analyze_e3_06_pilot.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/scripts/analyze_e3_06_pilot.py) into [e3-06_pilot_comparison.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/experiments/E3-06/e3-06_pilot_comparison.json):

- **Single-Factor Clean:** **`true`** — `diff_config_snapshots` confirmed ONLY `/video/display.MaximumFPS_Value` changed (`240 -> 60`); all other visual, upscaling (`MetalFX Auto` / `FSR2`), and `FSR3 Frame Generation = Enabled` controls stayed identical.
- **Limiter Enabled Verified:** `MaximumFPS_OnOff = true`, `MaximumFPS_Value = 60`, `summary.Data.fpsClamp = 60`.
- **Empirical Limiter Scope Under FSR3 Frame Generation:** **`caps_rendered_frames`**
  - In `uncapped_240_r1`: `min_frame_time_ms = 15.15 ms` (`max_inst_rendered_fps = 66.01 FPS`, `6` frames faster than `16.64 ms`).
  - In `cap_60_r1`: `min_frame_time_ms = 16.65 ms` (**hard ceiling at `60.06 FPS` rendered**, `0` frames `< 16.64 ms`), while **presentation FPS averaged `94.021 FPS` (`game_reported_max_fps = 108.88 FPS`)**.
  - **Proved behavior:** Cyberpunk 2077's in-game FPS limiter caps **base rendered frames (`<= 60` rendered / `<= 120` presented)**, NOT presentation output frames. Because `Mac17,2` renders `~48` base FPS at these settings (`< 60`), setting a `60` cap only clipped brief peaks above `60` rendered FPS (`-2.08%` average FPS).

### 1.3 Verified Measurements Comparison (`n = 1` vs `n = 1`)
| Metric | `uncapped_240_r1` (`COMPLETE`) | `cap_60_r1` (`INVALIDATED` power / `complete_verified` bench) | Delta (`%`) |
| :--- | :---: | :---: | :---: |
| **Rendered / Presented Frames** | `3,084` / `6,168` (`64.235 s`) | `3,019` / `6,038` (`64.220 s`) | `-2.11%` |
| **Rendered Avg FPS** | `48.011` | `47.011` | `-2.08%` |
| **Presentation Avg FPS** | `96.022` | `94.021` | `-2.08%` |
| **Min Frame Time (Peak Rendered FPS)** | `15.15 ms` (`66.01 FPS`) | **`16.65 ms` (`60.06 FPS`)** | `+9.90%` (`-9.01%` peak) |
| **1% Low FPS (Slowest 1% Mean)** | `37.709` | `36.914` | `-2.11%` |
| **P95 / P99 / Stddev (ms)** | `24.010` / `25.745` / `2.010` | `24.740` / `26.168` / `2.074` | `+3.04%` / `+1.64%` / `+3.19%` |
| **CPU / GPU / Combined Mean Power (W)** | `6.936` / `17.160` / **`24.096 W`** (`65/65` samples) | **`WITHHELD`** *(`9.46%` coverage due to EINTR)* | *Withheld* |
| **Est. Energy & Efficiency (CPU+GPU)** | `1,566.25 J` (`0.508 J/rend`, `0.254 J/pres`) | **`WITHHELD`** | *Withheld* |

**Limited Confidence Statement:** With `n = 1` baseline vs `n = 1` interrupted capped run, no power reduction claim or statistical inference can be drawn, and no universal optimization benefit is claimed. *(Settings restoration verified: Cyberpunk 2077 terminated cleanly, `MaximumFPS_Value = 240` restored, `canonical_settings_sha256 = 05abcb421f36d76d3814e51c572dea40aafa1aed39b1dafa375e17d7faf25004`, `full_canonical_sha256 = c037150823aaa26b4c071ccb7f80b4f25da66cfda51112a9acfd67b77bc117d8`, raw `sha256 = dbfd9d5e...`, `0` diffs against baseline.)*

---

## 2. `EINTR` Remediation & Filesystem Audit
- Added `run_with_eintr_retry(...)` + `request_cancel()` / `reset_cancel()` cooperative cancellation hooks in [overdrive_experiment.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/harness/overdrive_experiment.py).
- Wrapped `safe_listdir`, `safe_stat`, `safe_statvfs`, `safe_makedirs`, `safe_copy2`, `safe_replace`, `safe_read_bytes`, `safe_read_text`, and `sha256_file` with bounded retry (`max_retries = 3`), aborting retries immediately on `KeyboardInterrupt` or cooperative cancellation (`SIGTERM`).
- Audited and updated filesystem calls across [run_benchmark_workflow.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/scripts/run_benchmark_workflow.py) and [analyze_campaign.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/scripts/analyze_campaign.py), and wrapped the live polling loop in `except Exception` so loop faults can never leave a trial stuck in `COLLECTING`.

---

## 3. Complete Phase 3 Experiment Ledger (Honest Final Accounting)
| ID | Title | Final Status | Key Verified Finding |
| :--- | :--- | :--- | :--- |
| **`E3-01`** | Active-Load Power Cross-Validation | **`CONDITIONAL PASS`** (`E3-01_active_3d_r2`) | Filtered 2-channel `IOReport` CPU (`+0.187%` J, `0.879%` med abs err) & GPU (`+0.202%` J, `0.138%` med abs err) passed on `Mac17,2` build `25G332`; FSR3 2:1 FG semantics proved. |
| **`E3-02`** | Baseline Performance & Noise Floor | **`COMPLETE`** (`3 / 3` valid) | Rendered avg `47.849` (`CV 0.223%`, floor `0.445%`); Presentation `95.698`; 1% low `36.106` (`CV 2.813%`, floor **`5.625%`**); `P99` `26.074 ms` (`CV 0.909%`). |
| **`E3-03`** | Background Contention & Session Readiness | **`COMPLETE`** (`2` valid, `1` `fair` abort) | No meaningful FPS degradation (`-0.015%` avg, `+1.926%` 1% low, inside noise floor; `n=2` underpowered); background CPU `~6.6%–7.4%`; Session Readiness must be advisory-only. |
| **`E3-04`** | 5-Arm Graphics Configuration Matrix | **`DEFERRED`** *(not completed)* | Deferred to avoid bloated research sweep before product delivery. |
| **`E3-05`** | Thermal Soak Time Series | **`DEFERRED`** *(not completed)* | Deferred; `E3-03 r3` (`thermal_not_nominal:fair`) demonstrated runtime thermal carryover detection directly. |
| **`E3-06`** | FPS-Cap Efficiency Pilot (`240` vs `60`) | **`INCOMPLETE_POWER_INTERRUPTED`** | Proved Cyberpunk's FPS limiter caps **base rendered frames** (`min FT 16.65 ms` / `60.06 FPS`, while presentation stays `94.02 FPS`); `cap_60` full-run power withheld (`9.46%` coverage after `EINTR`). |
