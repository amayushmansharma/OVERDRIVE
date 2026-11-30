# OVERDRIVE Phase 3 — Experiment E3-01 Failure Investigation Report

**Date:** `2026-11-30`
**Trial Directory:** `phase-3/experiments/E3-01/trials/E3-01_active_3d_r1/`
**Outcome Under Original Analyzer (`e3_01_analysis.json`):** Benchmark artifact missing (`benchmark_parse: null`); CPU = `PARTIALLY_AGREES_WITH_BIAS_OR_VARIANCE`; GPU = `DIVERGENT_UNVALIDATED_AT_ACTIVE_LOAD`.
**Outcome Under Corrected Analyzer (`e3_01_reanalysis.json`):** `INCONCLUSIVE_NO_ACTIVE_3D_WORKLOAD` (both CPU & GPU integrated overlap energy agreed within `<= 0.54%`, and two analyzer defects plus absence of a completed 3D benchmark run explained the apparent divergence).

---

## 1. Raw Evidence Integrity & Inventory Verification
All original collected evidence in `phase-3/experiments/E3-01/trials/E3-01_active_3d_r1/raw/` was preserved untouched:
- `powermetrics_raw.plist`: `2,556,038` bytes (`90` NUL-delimited XML plist snapshots, `elapsed_ns` `1.006s–1.116s`, total duration `92.406s`).
- `overdrive_telemetry.jsonl`: `912,550` bytes (`90` JSONL samples, `sample_index` `0..89`, spanning `2026-11-30T14:15:56.912Z` to `14:17:25.936Z`).
- `UserSettings.pre.json` & `UserSettings.post.json`: `87,779` bytes each.
- `collectors_start_utc.txt`: `2026-11-30T14:15:56Z`; `collectors_end_utc.txt`: `2026-11-30T14:17:30Z`.
- Collector cleanup verified (`ps`): zero residual `powermetrics` or `overdrive` processes remain running.

---

## 2. Benchmark Artifact Discovery Investigation
**Pre- vs Post-Trial File & Directory Comparison:**
- `~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults` contains **only** the pre-existing historical directory `benchmark_2026-11-15_15-09-42/`:
  - `frames.csv`: `ino=3243498`, `116,008` bytes, `mtime=2026-11-15T09:41:09Z`, SHA-256 `30c5bd456fa1b72a...`
  - `summary.json`: `ino=3243499`, `2,447` bytes, `mtime=2026-11-15T09:41:09Z`, SHA-256 `44b8e323d38cb646...`
- Recursive search across `~/Library/Containers/com.cdprojektred.cyberpunk/` and `~/Library/Application Support/CD Projekt Red/` for any files created/modified on `2026-11-30` after `19:00 IST` (`13:30 UTC`) found **zero** `frames.csv` or `summary.json` files anywhere else, and only two modified Cyberpunk files:
  - `UserSettings.json` (`ino=2798779`, `87,779 B`, `mtime=2026-11-30T14:16:27Z`, identical SHA-256 `dbfd9d5e555a8cdf...`)
  - `saves/user.gls` (`ino=2798762`, `1,241 B`, `mtime=19:48 IST` — after collector exit)
- **Configuration Integrity:** `UserSettings.pre.json`, `UserSettings.post.json`, and live `UserSettings.json` share identical raw SHA-256 (`dbfd9d5e555a8cdf1c8e3dd37200ebe3156dfb99b89572f02a9f10d989089a3b`) and canonical rendering SHA-256 (`05abcb421f36d76d3814e51c572dea40aafa1aed39b1dafa375e17d7faf25004`), with zero diffs (`FSR3_FrameGeneration=true`, `Resolution=1800x1125`, `ResolutionScaling=FSR2`).
- **Conclusion:** `discover_new_benchmark_dir` failed appropriately because Cyberpunk 2077 never completed and wrote a benchmark output directory during the 90s observation window.

---

## 3. Workload Attribution: Did Active 3D Rendering Occur?
Inspection of all 90 intervals in both `powermetrics` (GPU `freq_hz`, `idle_ratio`, `gpu_power`) and OVERDRIVE (`target_process.cpu.utilization_one_core`) shows **no sustained ~64s 3D benchmark occurred**:
- **`14:15:57`–`14:16:11` (samples 0–13):** Menu/UI idle (`CPU 0.7–1.9 W`, `GPU 0.77–1.66 W`, `GPU freq 338–727 MHz`, Cyberpunk CPU `~145%`).
- **`14:16:12`–`14:16:15` (samples 14–16):** Brief 3s spike (`CPU 3.86–8.85 W`, `GPU 2.37–3.78 W`, `GPU freq 1001–1436 MHz`).
- **`14:16:16`–`14:16:22` (samples 17–24):** Return to idle (`CPU 0.62–0.72 W`, `GPU 0.76 W`, brief `0.25 W / 17.4%` dip at `14:16:15.969`).
- **`14:16:23`–`14:16:40` (samples 25–40):** ~16s CPU+light-GPU plateau (`CPU 8.1–8.7 W`, `GPU 1.9–3.7 W`, `GPU freq 562–1053 MHz`, Cyberpunk CPU `170–179%`) coinciding with Cyberpunk's `UserSettings.json` `mtime` touch at `14:16:27Z` — consistent with menu/shader/save activity rather than a full ~64s 3D benchmark pass.
- **`14:16:41`–`14:17:29` (samples 41–89):** Low GPU activity (`0.75–2.56 W`), with one 3s CPU burst (`10.8–14.7 W` at `14:16:57–58`, while GPU remained `1.1–1.3 W`).
- **Overall GPU power ceiling:** `max(gpu_power) = 3.7827 W`, `mean(gpu_power) = 1.371 W`, `ane_power = 0.0 W` across all 90 samples (`thermal_pressure = Nominal`). Zero windows reached `>= 5.0 W` active 3D GPU load (`active_3d_window_count = 0`).

---

## 4. Power Domains, Counter Units & Analyzer Defects Found

### 4.1 Verified Domain Equivalence & Units
- In `powermetrics_raw.plist` (`Mac17,2`), across all 90 intervals (`92.406 s`):
  - `processor.cpu_energy` sum = `314.370 J` == `sum(processor.cpu_power / 1000 * dt)` = `314.370 J` (exact `mW` / `mJ`).
  - `processor.gpu_energy` sum = `125.745 J` == `sum(processor.gpu_power / 1000 * dt)` = `125.745 J` (`gpu.gpu_energy` sum = `125.742 J`, differing by only `3 mJ` integer rounding across 90 records).
  - Filtered OVERDRIVE `IOReport` (`CPU Energy(mJ)` and `GPU Energy(nJ)`, 2 channels, `provider=2.0.0-filtered`) measures the **equivalent CPU and GPU hardware energy domains** as `powermetrics` (`0.54%` CPU and `0.02%` GPU integrated agreement over the exact common overlap window).
- **Root-Cause Defect #1 (Confirmed & Fixed — Floor Quantization Timeline Bias `-0.525s`):**
  - `powermetrics -f plist` **floors** (`floor()`) XML `<date>` tags to whole seconds (`14:16:13.9xx -> 14:16:13Z`), introducing `-0.5s` expected truncation bias relative to wall time.
  - Original `analyze_e3_01.py` averaged `raw_t_end - cum_elapsed`, placing `powermetrics` start `T0` at `14:15:56.908Z` — **0.5250 seconds too early**.
  - **Fix:** Solved exact floor-inequality interval intersection `L = max(raw - cum) <= T0 < min(raw + 1 - cum) = U`, pinning physical `T0` to **`[14:15:57.424892Z, 14:15:57.441990Z]`** (**17.10 ms** window width, midpoint **`14:15:57.433441Z`**, **0 / 90 floor mismatches**).
- **Root-Cause Defect #2 (Confirmed & Fixed — `gpu.gpu_energy` Priority & Workload Gate):**
  - Updated `load_powermetrics_plist_stream` to use `processor.cpu_power` / `processor.gpu_power * elapsed_s` (and prefer `processor.gpu_energy` over `gpu.gpu_energy`).
  - Updated `analyze_cross_validation` to require verified active 3D workload (`benchmark_present` or sustained `>= 5.0 W` GPU windows) before declaring a pass/fail active-load verdict, preventing idle/menu spikes (`>2.0 W`) from triggering false `DIVERGENT` verdicts.
  - Note on `OD[0]`: `sample_index=0` has `interval_s = 0.001304s` at `14:15:56.912Z` (prior to `powermetrics` `T0`), plus `OD[1]` captures startup CPU burst before/spanning `T0`, causing window `0` (`14:15:57.433Z`) alone to account for the `max=+254.6%` CPU outlier (`PM=0.79 W` vs `OD=2.79 W`).

---

## 5. Timestamp-Aligned Comparison Summary (`86` Matched Windows, `88.503s` Overlap)
Exact overlap: `2026-11-30T14:15:57.433441Z` to `14:17:25.936000Z` (start offset `0.523s`, end offset `3.904s`). Full 86-row aligned table exported in `e3_01_timestamp_aligned_table.csv`.

| Metric (`n = 86` windows) | CPU (`powermetrics` vs OVERDRIVE) | GPU (`powermetrics` vs OVERDRIVE) |
| :--- | :---: | :---: |
| Reference (`powermetrics`) Mean / Median / Min / Max (W) | `3.4178` / `1.7728` / `0.4119` / `14.7289` | `1.3713` / `1.1498` / `0.4849` / `3.7827` |
| Candidate (`OVERDRIVE IOReport`) Mean / Median / Min / Max (W) | `3.4398` / `1.8303` / `0.4256` / `13.0938` | `1.3712` / `1.2503` / `0.4768` / `3.5826` |
| **MAE (W)** | **`0.2309 W`** *(was `0.632 W`)* | **`0.1174 W`** *(was `0.218 W`)* |
| **RMSE (W)** | **`0.4848 W`** *(was `1.234 W`)* | **`0.2103 W`** *(was `0.381 W`)* |
| **Signed Mean Bias (OD − PM, W)** | **`+0.0220 W`** | **`-0.0002 W`** |
| **Median Abs Relative Error (%)** | **`5.111%`** *(was `10.94%`)* | **`2.756%`** *(was `6.90%` / `11.20%`)* |
| **Total Integrated Overlap Energy (J)** | `306.131 J` vs `307.786 J` (**`+0.5407%`**) | `121.761 J` vs `121.784 J` (**`+0.0184%`**) |
| **Workload-Gated Validation Verdict** | **`INCONCLUSIVE_NO_ACTIVE_3D_WORKLOAD`** | **`INCONCLUSIVE_NO_ACTIVE_3D_WORKLOAD`** |

### Representative Timestamp-Aligned Windows (`e3_01_timestamp_aligned_table.csv`)
| `pm_index` | Window Start (UTC) | `dt (s)` | `PM CPU (W)` | `OD CPU (W)` | CPU Diff | `PM GPU (W)` | `OD GPU (W)` | GPU Diff | GPU Freq | Regime |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| `0` | `14:15:57.433441` | 1.006 | 0.787 | 2.791 | +2.004 W | 0.782 | 0.783 | +0.001 W (+0.2%) | 338 MHz | Startup overlap |
| `2` | `14:15:59.461312` | 1.018 | 0.731 | 0.788 | +0.057 W | 0.771 | 0.771 | -0.0004 W (-0.1%) | 338 MHz | Menu idle |
| `15` | `14:16:12.683179` | 1.014 | 8.610 | 7.994 | -0.616 W | 3.783 | 3.067 | -0.715 W (-18.9%) | 1001 MHz | Sharp burst edge |
| `35` | `14:16:33.890218` | 1.026 | 8.133 | 8.163 | +0.030 W | 2.002 | 2.007 | +0.005 W (+0.2%) | 571 MHz | Steady 16s plateau |
| `36` | `14:16:34.916327` | 1.060 | 8.136 | 8.176 | +0.040 W | 2.004 | 2.006 | +0.002 W (+0.1%) | 571 MHz | Steady 16s plateau |
| `58` | `14:16:58.294312` | 1.018 | 6.881 | 9.541 | +2.660 W | 1.341 | 1.292 | -0.049 W (-3.6%) | 634 MHz | CPU spike boundary |

---

## 6. Root Cause Summary & Regression Tests
1. **Primary Failure Cause (Benchmark Discovery & Verdict Gating):** No Cyberpunk 2077 benchmark executed/completed (`benchmarkResults` unchanged since `2026-11-15`; GPU maxed at `3.78 W`). No `frames.csv` / `summary.json` existed anywhere else.
2. **Primary Divergence Cause (Analyzer Defect):** `analyze_e3_01.py` failed to account for `powermetrics` XML plist `<date>` floor truncation, shifting the reference timeline `-0.525s` and creating artificial step-edge errors; it also lacked an active-load verdict gate.
3. **Genuine Residual Behavior:** Once floor-aligned, integrated CPU (`+0.54%`) and GPU (`+0.02%`) energy agree tightly, and steady plateaus (`pm_index 35–36`) agree to `0.1%–0.5%`. Remaining window-level scatter (`MAE 0.23 W CPU / 0.12 W GPU`) occurs strictly on sharp `<1s` impulses split across asynchronous 1-second bin boundaries.
4. **Regression Tests Verified Passing After Fix:**
   - [test_analyze_e3_01.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/scripts/tests/test_analyze_e3_01.py): `2 / 2` tests (`test_floor_truncated_plist_anchor_recovery_without_half_second_bias`, `test_inconclusive_gate_rejects_idle_menu_trace_without_benchmark`) — **PASS (`0.027s`)**.
   - [test_experiment_harness.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/harness/tests/test_experiment_harness.py): `5 / 5` tests — **PASS (`0.028s`)**.
   - `./scripts/run_tests.sh release`: `43 / 43` native Swift tests across 6 suites — **PASS (`0.751s`)**.

---

## 7. Targeted Remediation Verification (Pre-`E3-01_r2`)
Following independent review of `OVERDRIVE_PHASE_3_REVIEW.zip`, all 10 pre-`r2` hardening requirements were implemented and verified without modifying any `r1` raw evidence (`powermetrics_raw.plist`, `overdrive_telemetry.jsonl`, `UserSettings.pre.json`, `UserSettings.post.json`):

1. **Three-Gate Active Workload Validation (`analyze_e3_01.py`):** Validation now requires simultaneous `complete_verified` benchmark artifact (`>= 20s`), temporal attribution inside telemetry session, `>= 85%` benchmark telemetry coverage, and `>= 10` sustained active GPU (`>= 5.0 W`) windows covering `>= 50%` of the benchmark window (`1` sample with a benchmark or `> 5W` GPU without a benchmark both reject cleanly).
2. **Equal-Coverage Domain Intersection & Stream Integrity (`analyze_e3_01.py`):** Per-domain (`cpu`, `gpu`) shared valid interval intersections (`99.973%` shared on `r1`), gap/duplicate/self-overlap (`> 10 ms`) detection, separate whole-session vs benchmark-window agreement, and invalid sample exclusion.
3. **Timestamp Validation & Sensitivity (`analyze_e3_01.py`):** Rejects `L > U` (`INVALIDATED_TIMESTAMP_ANCHOR`), quantifies lower/upper anchor sensitivity (`CPU +0.570% / +0.562%`; `GPU +0.045% / +0.050%` integrated session discrepancy on `r1`), measures OVERDRIVE `wall_time_utc` vs monotonic drift (`max 7.93 ms`) and `SamplingCoordinator` latency (`mean 3.50 ms`, `max 10.18 ms`), and explicitly separates the `17.10 ms` `powermetrics` anchor bound width from full cross-collector synchronization uncertainty.
4. **Hardened Collector Readiness & Safety (`run_e3_01.sh`):** Aborts safely via `verify_collectors_readiness` if either collector fails or times out (`>= 1` parsed JSON line + `>= 1` `</plist>` document required while both PIDs remain alive), records `readiness_timestamps.json`, updates `trial_record.json` state (`ABORTED`/`INTERRUPTED`), verifies collector process termination, never force-kills Cyberpunk, and prominently prompts manual in-game cancellation (`Esc`) on thermal stops.
5. **Trial Isolation & Pre/Post Benchmark Inventory (`overdrive_experiment.py`, `run_e3_01.sh`):** Defaults next retry to `E3-01_active_3d_r2`, strictly rejects existing trial directories, snapshots pre/post `inode`/`size`/`mtime_ns`/`sha256` across `benchmarkResults` (catching both new directories and newly updated artifacts in pre-existing directories), waits up to 10s for file stabilization, and enforces `complete_verified` parsing.
6. **Frozen Acceptance Criteria & Methodology (`acceptance_criteria.json`):** Direct counter/interval product integration only (`direct_interval_energy_joules`; trapezoidal explicitly guarded for instantaneous point samples only). All **7 / 7** analyzer regression tests (`test_analyze_e3_01.py`), **9 / 9** harness regression tests (`test_experiment_harness.py`), and **43 / 43** Release Swift tests passed.
