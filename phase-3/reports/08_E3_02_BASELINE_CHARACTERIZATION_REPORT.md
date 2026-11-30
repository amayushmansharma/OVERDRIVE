# OVERDRIVE Phase 3 — Experiment E3-02 Baseline Performance Characterization Report

**Date:** `2026-11-30`
**Experiment ID:** `E3-02` (`baseline_locked_1hz`, Replicates `r1`, `r2`, `r3`)
**Status:** **`COMPLETE` (`3 / 3` valid trials, `0` excluded trials)**
**Target Host & Build:** `Mac17,2` (Apple M5 10c CPU / 10c GPU, 16 GB Unified Memory, macOS `26.7.2` Build `25G332`)
**Locked Game Profile:** Cyberpunk 2077 `2.31` — `1800x1125` Fullscreen, MetalFX `Auto` (`ResolutionScaling=FSR2`), FSR3 Frame Generation `Enabled` (`frameGenerationType=1`), `CrowdDensity=Medium`, `TextureQuality=High`, `RayTracing=false`, `MaximumFPS=240`, `canonical_settings_sha256=05abcb421f36d76d3814e51c572dea40aafa1aed39b1dafa375e17d7faf25004`

---

## 1. Per-Trial Verified Results (`n = 3`)

All three trials executed under AC power (`Low Power Mode = 0`), started at `thermal.state = nominal`, recorded lightweight `1 Hz` OVERDRIVE telemetry (no `sudo`, no `--experimental-power`), and verified identical pre/post `UserSettings.json` hashes (`0` diffs).

| Metric | `r1` *(recovered from raw)* | `r2` | `r3` |
| :--- | :---: | :---: | :---: |
| **Completeness / FG Semantics** | `complete_verified` (`fsr3_enabled_2x`) | `complete_verified` (`fsr3_enabled_2x`) | `complete_verified` (`fsr3_enabled_2x`) |
| **Rendered / Generated / Presented** | `3,073` / `3,073` / `6,146` | `3,081` / `3,081` / `6,162` | `3,067` / `3,067` / `6,134` |
| **Benchmark Duration (s)** | `64.229` | `64.245` | `64.238` |
| **Rendered Avg FPS** | `47.845` | `47.957` | `47.744` |
| **Presentation Avg FPS** | `95.689` | `95.915` | `95.489` |
| **Game-Reported Avg (Min–Max)** | `95.692` (`82.927–111.256`) | `95.916` (`82.854–112.061`) | `95.490` (`82.515–111.009`) |
| **1% Low FPS (Slowest 1% Mean)** | `37.276` | `35.459` | `35.581` |
| **1% Low FPS (Reciprocal P99)** | `38.757` | `38.116` | `38.192` |
| **Median Frame Time (ms)** | `20.660` | `20.630` | `20.750` |
| **P95 / P99 Frame Time (ms)** | `24.114` / `25.802` | `24.140` / `26.236` | `24.237` / `26.184` |
| **Frame Time Stddev (ms) / >2x Med** | `2.036` / `0` frames | `2.277` / `1` frame | `2.150` / `2` frames |
| **Telemetry Samples (Total / In-Window)** | `82` / `64` (`98.09%` cov) | `71` / `64` (`98.06%` cov) | `107` / `64` (`98.07%` cov) |
| **Missed Deadlines / PID Drift** | `0` / `false` (`PID 24180`) | `0` / `false` (`PID 24180`) | `0` / `false` (`PID 24180`) |
| **Thermal / Memory Pressure / LPM** | `nominal` / `warn` / `false` | `nominal` / `normal, warn` / `false` | `nominal` / `warn` / `false` |

> *Timing note:* In-benchmark telemetry windows remain classified as estimates (`window_is_estimate = true`, `window_source = estimated_from_file_mtime_and_prompt_epoch`, uncertainty `~1.25 s`) due to filesystem write-flush latency on `frames.csv` / `summary.json`.

---

## 2. Baseline Variability & Practical Noise Floor

Computed across `n = 3` verified replicates by [analyze_campaign.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/scripts/analyze_campaign.py):

| Metric | Mean | Median | Sample Stddev (`s`) | Min – Max (Range %) | **CV (%)** | **Practical Noise Floor (`2 * CV%`)** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Rendered Avg FPS** | `47.849` | `47.845` | `0.106` | `47.744 – 47.957` (`0.445%`) | **`0.223%`** | **`0.445%`** |
| **Presentation Avg FPS** | `95.698` | `95.689` | `0.213` | `95.489 – 95.915` (`0.445%`) | **`0.223%`** | **`0.445%`** |
| **1% Low FPS (Slowest 1% Mean)** | `36.106` | `35.581` | `1.016` | `35.459 – 37.276` (`5.106%`) | **`2.813%`** | **`5.625%`** |
| **Median Frame Time (ms)** | `20.680` | `20.660` | `0.062` | `20.630 – 20.750` (`0.581%`) | **`0.302%`** | **`0.604%`** |
| **P95 Frame Time (ms)** | `24.164` | `24.140` | `0.065` | `24.114 – 24.237` (`0.510%`) | **`0.268%`** | **`0.537%`** |
| **P99 Frame Time (ms)** | `26.074` | `26.184` | `0.237` | `25.802 – 26.236` (`1.659%`) | **`0.909%`** | **`1.819%`** |
| **Frame Time Pop. Stddev (ms)** | `2.155` | `2.150` | `0.121` | `2.036 – 2.277` (`11.210%`) | **`5.597%`** | **`11.194%`** |
| **Benchmark Duration (s)** | `64.237` | `64.238` | `0.008` | `64.229 – 64.245` (`0.025%`) | **`0.012%`** | **`0.025%`** |

### Key Conclusions for OVERDRIVE
1. **Average FPS stability is exceptional (`CV = 0.223%`, noise floor `0.445%`),** confirming that 3 replicates on AC power at `nominal` thermal state give tight mean throughput baselines.
2. **Tail frame pacing has a meaningful noise floor (`1% low CV = 2.813%`, `2 * CV% = 5.625%`; `P99 FT CV = 0.909%`, `2 * CV% = 1.819%`).** Any optimization feature in the OVERDRIVE app that changes `1% low FPS` by less than `~5.6%` (or mean FPS by less than `~0.45%`) falls within normal run-to-run variance and must be labeled `Within Noise Floor` rather than claimed as a win.
3. **16 GB Unified Memory pressure signal:** Even in a clean quiet session, macOS reported `memory.pressure.level = warn` throughout `r1` and `r3` (and alternating `normal`/`warn` in `r2`), indicating Cyberpunk 2077 already pushes a 16 GB Apple M5 near memory pressure saturation.

---

## 3. Artifact Integrity, Engineering Hardening & Workflow Improvement
- **Raw Preservation & Hashing:** All three trials preserved unmodified `UserSettings.pre.json`, `UserSettings.post.json`, `frames.csv`, `summary.json`, `overdrive_telemetry.jsonl`, and `readiness_timestamps.json`. Every preserved `frames.csv` and `summary.json` SHA-256 matched `benchmark_discovery.json` and `trial_record.json` identically (`65 / 65` entries in `phase-3/evidence/SHA256SUMS.txt` verified OK).
- **Post-Crash Schema Remediation & r1 Recovery:** Fixed `thermal.state` categorical string parsing (`nominal`, `fair`, `serious`, `critical`) in [overdrive_experiment.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/harness/overdrive_experiment.py), recovered `r1` from untouched `raw/`, added crash-safe post-processing + `--resume`, and verified zero active collectors afterward.
- **Final-Trial Cooldown Removal:** Updated [run_benchmark_workflow.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/scripts/run_benchmark_workflow.py) (`plan_pending_trial_slots` + `effective_cooldown_for_slot`) so cooldown runs **only between consecutive trials**, never after the final trial.

---

## 4. Next Bounded Consumer-Focused Experiment (`E3-03`, `AWAITING_APPROVAL`)
To keep Phase 3 lean and directly tied to shippable features in the native macOS `OVERDRIVE.app`:
- **Next Experiment:** `E3-03` — **Pre-Launch Session Readiness / Background Contention Impact** (`requires_sudo: false`, **3 bounded contention replicates** compared directly against the 3 verified `E3-02` clean replicates; `cooldown_seconds: 120` skipped after trial #3).
- **Consumer Feature Validated:** Directly calibrates OVERDRIVE.app's **Session Readiness Check** (identifying whether elevated background RAM/CPU contention triggers measurable `1% low FPS` drops exceeding the `5.625%` noise floor on 16 GB M5, rather than relying on generic placebo "RAM cleaner" toggles).
