# 09 — Cyberpunk 2077 Benchmark File Verification

**Experiment ID:** `A-05` (`audit/probes/cyberpunk_bench_parser.py` → `audit/evidence/A05_cyberpunk_bench_crossval.txt`, SHA-256: `c1b212563b1ea81b3ff11132cc08c61adadde4b57ee3b4c7997ecbc02238801c`)  
**Exit Status:** `0`

## 1. File Completeness & Structure
Inspecting the full `benchmark_2026-11-15_15-09-42/` directory (remediating Concern I, where Phase 1 only read `head -n 60`):
- **`frames.csv` (`116,008` bytes):** Complete run of **3,163 frames** (indices `0` through `3162`), columns: `Frame index`, `Frame time (ms)`, `FSR3 Frame Generation (ms)`, `CPU memory (MB)`, `GPU memory (MB)`. Zero NaN/negative/zero/out-of-order rows.
- **`summary.json` (`2,447` bytes):** `RootType = "worldBenchmarkSummary"`, records `gameVersion` (`"2.31"`), `renderWidth` (`2048`), `renderHeight` (`1280`), `averageFps`, `minFps`, `maxFps`, `time`, `frameNumber`, `MFXEnabled`, `DRSEnabled`, etc.
- **Overwriting / Association:** Each run writes to a timestamped directory (`benchmark_YYYY-MM-DD_HH-MM-SS/`), so runs do **not** overwrite previous results, and `summary.json` directly associates each run with its active graphics/upscaling settings.

## 2. Mathematical Results & Cross-Validation (`A-05`)

| Metric | `frames.csv` Computed | `summary.json` Reported | Discrepancy & Explanation |
| :--- | :--- | :--- | :--- |
| **Frame Count** | `3163` | `3163` | **Exact match** |
| **Total Duration** | `64.241450 s` | `64.233047 s` | `8.40 ms` diff (2-decimal rounding of `Frame time (ms)` in CSV) |
| **Average FPS** | `49.236124` (`N / total_s`) | `49.242565` | `0.0064 FPS` diff (same rounding) |
| **Median / P95 / P99 / P99.9 FT** | `20.76` / `29.12` / `29.24` / `29.34 ms` | Not reported | Added by parser |
| **1% Low FPS (Reciprocal P99)** | `34.20 FPS` (`1000 / 29.24`) | Not reported | Explicitly defined method |
| **1% Low FPS (Slowest 1% Mean)** | `33.71 FPS` (`1000 / mean(slowest 32)`) | Not reported | Explicitly defined alternative |
| **Min / Max FPS** | `24.18` / `143.68 FPS` (raw single-frame `1000/41.36`, `1000/6.96`) | `34.34` / `79.94 FPS` | **Significant diff:** Game's `minFps`/`maxFps` use a rolling window or outlier exclusion, not single-frame reciprocals. |
