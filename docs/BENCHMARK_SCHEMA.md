# Benchmark Schema, Statistics & Methodology

## Supported Schema (Cyberpunk 2077 Mac Native `worldBenchmarkSummary`)
- **`frames.csv`:** UTF-8 (BOM tolerated), LF/CRLF, RFC-4180 quoting, duplicate raw/normalized header rejection, required columns `Frame index` (`0, 1, ..., N-1` strictly contiguous) and `Frame time (ms)` (strictly finite `> 0`).
- **`summary.json`:** Strict pure-Swift RFC-8259 parser rejecting duplicate keys, `NaN`/`Infinity`, boolean numeric fields, nesting depth `> 32`, `RootType == "worldBenchmarkSummary"`, positive `time`/`averageFps`/`minFps`/`maxFps`/`frameNumber`, and `minFps <= averageFps <= maxFps`.

## Mathematical Definitions
- **Average FPS:** `N / (sum(frame_times_ms) / 1000.0)` using Neumaier compensated summation (not the arithmetic mean of instantaneous FPS).
- **Percentiles:** Linear interpolation `rank = (N - 1) * (p / 100.0)` on sorted frame times (`median`, `P95`, `P99`, `P99.9`).
- **Low FPS (kept strictly distinct):**
  - `one_pct_low_fps_reciprocal_p99 = 1000.0 / P99_ms`
  - `one_pct_low_fps_slowest_1pct_mean = 1000.0 / mean(slowest ceil(0.01 * N) frames)`
  - Corresponding `0.1%` metrics with `sufficient_for_01pct_low = (N >= 1000)`.
- **Completeness & Rounding Tolerance:** Sums per-frame half-ULP decimal precision ($\sum 0.5 \times 10^{-d_i}$) plus a `0.0001 s` IEEE-754 float accumulation margin. Scientific notation (`e`/`E`) is explicitly rejected by the fixed-decimal schema. `game_reported_min_fps` and `game_reported_max_fps` are preserved separately from single-frame reciprocals.
- **File Stability & Concurrent-Write Limitation:** Reads via `open(O_RDONLY | O_NOFOLLOW)`, `fstat`, bounded `read()`, post-read `fstat`/`lstat`, and re-stats both `frames.csv` and `summary.json` before returning `complete_verified`. Without mandatory kernel file locks (avoided to never lock game files), sub-tick concurrent writes remain a theoretical POSIX limitation.
- **2x-Median Slow Frames:** Heuristic threshold `2 * median_frame_time_ms`; not claimed as direct perceptual stutter.
