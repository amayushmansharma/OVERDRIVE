# OVERDRIVE Phase 3 — Experiment E3-01 Recovery & Active-Load Validation Report

**Date:** `2026-11-30`
**Trial ID:** `E3-01_active_3d_r2` (`phase-3/experiments/E3-01/trials/E3-01_active_3d_r2/`)
**Final Verdicts:**
- **CPU (`power.cpu.experimental` vs `powermetrics cpu_power`):** **`CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD`**
- **GPU (`power.gpu.experimental` vs `powermetrics gpu_power`):** **`CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD`**
- **Benchmark Artifact Status:** **`complete_verified`** (`fsr3_enabled_2x`)
- **Scope Boundary:** Verified on `Mac17,2` (Apple M5, 16 GB, macOS `26.7.2` Build `25G332`) for Cyberpunk 2077 (`2.31`, `1800x1125`, `MFXEnabled=true`, `FSR3FrameGenEnabled=true`) only. Does not establish physical wall-outlet calibration or universal multi-hardware transferability.

---

## 1. Frame-Generation Accounting Investigation & Swift Parser Fix
Inspecting `r2/raw/benchmark_artifact/frames.csv` and `summary.json` proved empirically why the initial parser rejected `r2`:
- `frames.csv` header: `Frame index, Frame time (ms), FSR3 Frame Generation (ms), CPU memory (MB), GPU memory (MB)` (`3,060` rows, `0..3059`).
- **Empirical proof (not assumption):**
  - `sum(Frame time (ms)) / 1000` = **`64.246120 s`**, matching `summary.Data.time` (`64.245399 s`, difference `0.000721 s <= 0.0154 s` per-token half-ULP tolerance + `0.1 ms` margin).
  - Across **100%** of all `3,060` rows (`fg_column_half_frame_time_match_ratio = 1.0000`), `FSR3 Frame Generation (ms) == Frame time (ms) / 2` within rounding precision (`sum = 32.123130 s`), whereas in the historical non-FG `2026-11-15` run (`3,163` rows, `FSR3FrameGenEnabled=false`, `frameGenerationType=0`), `FSR3 Frame Generation (ms) == Frame time (ms)` across **100%** of rows (`fg_column_equal_frame_time_match_ratio = 1.0000`).
  - `summary.Data.frameNumber` = **`6,120`** (`2 * 3,060`), and `summary.Data.averageFps` = **`95.2597 FPS`** (`6120 / 64.2454 s`), matching `presentation_avg_fps = 6120 / 64.246120 = 95.2587 FPS` (`diff = 0.00107 FPS <= 0.0238 FPS` propagated tolerance).
- **Separated Benchmark Metrics Produced (`BenchmarkFrameStatistics`):**
  - `recorded_frame_count`: `3,060` | `rendered_frame_count`: `3,060` | `generated_frame_count`: `3,060` | `presentation_frame_count`: `6,120`
  - `rendered_avg_fps`: **`47.629 FPS`** (`min_inst=26.10`, `1% low slowest_1pct_mean=36.44`, `median FT=20.72 ms`, `p95=24.16 ms`, `p99=25.98 ms`, `stddev=2.01 ms`, `frames >2x median = 0`)
  - `presentation_avg_fps`: **`95.259 FPS`** (`game_reported_average_fps=95.260`, `minFps=82.701`, `maxFps=109.760`)
  - `frame_generation_status`: `fsr3_enabled_2x`
- **Historical 3,163-frame (`2026-11-15`) regression:** Verified continuing to pass cleanly as `disabled` (`recorded=3163, rendered=3163, generated=0, presentation=3163, rendered_avg_fps=49.2361`).

---

## 2. Benchmark Window Attribution & Discovery Classification (`existing_directory_updated_artifacts`)
- Why `benchmark_discovery.json` logged `existing_directory_updated_artifacts` for `benchmark_2026-11-30_20-07-50`:
  - Cyberpunk created the **empty** folder `benchmark_2026-11-30_20-07-50` (`dir_inode=10048306`, `dir_mtime=20:07:50.556 IST`, `"frames_csv": null, "summary_json": null`) at benchmark launch **just seconds before** `preflight_and_before.json` (`14:37:55Z` = `20:07:55 IST`) snapshotted `before_benchmark_inventory`.
  - During `14:37:57Z–14:38:15Z`, Cyberpunk loaded the benchmark scene; from **`14:38:15.576Z` to `14:39:19.822Z`** (`64.246 s`), it executed the active 3D benchmark pass at `1620 MHz` GPU (`~17 W`, `idle_ratio=0.00`), flushing `frames.csv` at `14:39:19.822Z` (`inode=10048515`, `111,134 B`) and `summary.json` at `14:39:20.070Z` (`inode=10048516`, `2,453 B`).
  - `discover_updated_benchmark_dir` detected the newly populated files in that folder, stabilized cleanly, and copied both into `r2/raw/benchmark_artifact/`.
- **Telemetry Attribution:**
  - `collectors_start_utc`: `14:37:57Z`, readiness verified `14:37:59Z`, `collectors_end_utc`: `14:39:34Z`.
  - Overlap span: `14:37:58.447Z`–`14:39:26.775Z` (`88.328 s`), covering **`99.977%` (`64.231 s` / `64.246 s`)** of the entire `64.246s` benchmark window (`59` matched windows, `59 / 59` with GPU `>= 5 W`, `98.12%` sustained active GPU coverage inside the benchmark window).
  - `powermetrics` floor-intersection anchor `[14:37:58.431288Z, 14:37:58.462856Z]` (`31.57 ms` width, `0 / 90` floor mismatches).
  - OVERDRIVE stream integrity: `0` duplicate/missing indices, `0` gaps `> 250 ms`, `0` corrupted overlaps `> 10 ms`, `max_wall_vs_mono_drift_ms = 3.22 ms`, `mean_sampling_duration_ms = 3.05 ms`, **`99.977%` shared valid coverage** for both CPU and GPU.

---

## 3. CPU & GPU Validation Results vs Frozen Acceptance Criteria

### 3.1 Verified `64.231 s` Benchmark Window (`59` Windows)
| Metric | CPU (`powermetrics` vs OVERDRIVE) | GPU (`powermetrics` vs OVERDRIVE) | Frozen Pass Threshold |
| :--- | :---: | :---: | :---: |
| Reference Mean / Median / Min / Max (W) | `7.067` / `7.090` / `5.769` / `8.404` | `17.002` / `17.195` / `15.113` / `17.808` | — |
| OVERDRIVE Mean / Median / Min / Max (W) | `7.070` / `7.039` / `5.863` / `8.122` | `17.000` / `17.171` / `15.192` / `17.812` | — |
| **MAE / RMSE / Signed Bias (W)** | `0.0754` / `0.0973` / **`+0.0027 W`** | `0.0320` / `0.0504` / **`-0.0011 W`** | — |
| **Median Abs Relative Error (%)** | **`0.879%`** | **`0.138%`** | `<= 5.0%` |
| **P95 Abs Relative Error (%)** | **`2.471%`** | **`0.604%`** | `<= 10.0%` |
| **Max Abs Relative Error (%)** | `3.784%` | `1.272%` | *(reported)* |
| **Integrated Benchmark Energy (J)** | `453.680 J` vs `454.531 J` (**`+0.187%`**) | `1089.933 J` vs `1092.130 J` (**`+0.202%`**) | `<= 5.0%` |
| **Anchor Sensitivity `[L, U]` (`J` / Med%)** | `+0.186%..+0.189%` / `0.917%..0.871%` | `+0.209%..+0.195%` / `0.143%..0.130%` | Consistent across `[L, U]` |
| **Verdict** | **`CROSS_VALIDATED`** | **`CROSS_VALIDATED`** | **PASS** |

### 3.2 Whole `88.308 s` Session Context (`83` Windows, Includes Loading + Post-Bench CPU Peak)
- **CPU Whole Session:** `655.816 J` PM vs `657.035 J` OD (**`+0.186%`**), median abs rel err **`1.058%`**, MAE `0.248 W`, p95 `18.62%` (loading/transition edge jumps up to `16.98 W` / `29.0%` max).
- **GPU Whole Session:** `1370.174 J` PM vs `1370.367 J` OD (**`+0.014%`**), median abs rel err **`0.183%`**, MAE `0.138 W`, p95 `10.30%` (loading dip transition `64.5%` max when GPU dropped from `16.5 W` to `2.3 W` at `PM[05]`/`PM[78]`).

---

## 4. Separated Efficiency Metrics (CPU+GPU Subset Only, Classified as Estimates)
Computed because `benchmark_coverage >= 99.9%` (`>= 95%` gate), frame-generation accounting verified (`3060` rendered / `3060` generated / `6120` presented), and both CPU & GPU passed cross-validation (`1089.93 J + 453.68 J = 1543.61 J` PM; `1092.13 J + 454.53 J = 1546.66 J` OD). Because the benchmark window is inferred from filesystem `st_mtime` (`window_source="estimated_from_file_mtime"`, `window_is_estimate=true`, `window_uncertainty_s=1.2483 s`, `summary_vs_csv_flush_skew_s=0.248 s`), all dependent `efficiency_metrics` are explicitly classified as estimates (`is_estimate=true`, `estimate_classification="estimated_from_file_mtime_window"`):
- **Rendered-Frame Efficiency Estimate (`3,060` natively rendered frames):**
  - `0.5044 J / rendered frame` (`powermetrics`: CPU `0.1483 J` + GPU `0.3562 J`) | `0.5054 J / rendered frame` (`OVERDRIVE`)
  - **`1.982` rendered frames/J** (PM) / **`1.978` rendered frames/J** (OD)
- **Presentation-Frame Efficiency Estimate (`6,120` output frames including `3,060` FSR3-interpolated frames):**
  - `0.2522 J / presented frame` (PM) | `0.2527 J / presented frame` (OD)
  - **`3.965` presented frames/J** (PM) / **`3.957` presented frames/J** (OD)
- *Critical note:* Covers CPU + GPU rails only (excludes DRAM, SoC uncore, ANE, display, and AC wall power). Thermal pressure remained `Nominal` throughout.

---

## 5. Integrity, Cleanup & Test Summary
- **Config Integrity:** `UserSettings.pre.json == UserSettings.post.json` (`canonical_settings_sha256 = 05abcb42...`, `0` diffs).
- **Collector Cleanup:** `ps` verified zero residual `powermetrics` or `overdrive` processes running.
- **Preserved Raw Evidence:** All `r1/raw/*` and `r2/raw/*` checksums verified intact via `SHA256SUMS.txt`.
- **Automated Regression Tests:** Debug Swift (`45/45`), Release Swift (`45/45`), Python `test_analyze_e3_01.py` (`9/9`), Python `test_experiment_harness.py` (`11/11`) — all passing.
