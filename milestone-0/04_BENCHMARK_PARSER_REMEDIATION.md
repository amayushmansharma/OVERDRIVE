# 04 — Benchmark Parser Remediation

**Corrected Probe:** `milestone-0/probes/cyberpunk_bench_parser_v2.py`  
**Real Benchmark Reproduction:** `milestone-0/evidence/benchmark/M0_bench_reproduction.txt`

## 1. Defects Fixed from `audit/probes/cyberpunk_bench_parser.py`
1. **Strict Frame Index Continuity:** Enforces `0, 1, 2, ..., N-1` (`idx == expected_idx`), rejecting missing indices (`0, 1, 3`), wrong starting index, negative/overflow indices, and booleans.
2. **Strict CSV Structural & Encoding Validation:** Uses `csv.reader(..., strict=True)`, UTF-8 strict decoding, checks duplicate raw & normalized headers, and rejects rows with missing or unexpected extra fields.
3. **Strict Numeric & Aggregate Finiteness:** Rejects `bool`, `NaN`, `±Inf`, `0`, negative values, and verifies `math.isfinite` on all derived metrics.
4. **Strict JSON Summary Validation:** Uses `object_pairs_hook` to reject duplicate JSON keys, `parse_constant` to reject `NaN`/`Infinity`, `_is_strict_int`/`_is_strict_number` to reject `bool` (`isinstance(True, int)`), and enforces `minFps <= averageFps <= maxFps`.
5. **Completeness & File Stability:** Distinguishes `COMPLETE_VERIFIED` vs `STANDALONE_UNVERIFIED`, checks file size/mtime stability (`check_file_stability`), and derives cumulative 2-decimal CSV rounding tolerance: `duration_tolerance_s = (0.005 * N) / 1000.0 + 0.005`.
6. **Explicit Metric Separation:** Separates `game_reported_min_fps` / `game_reported_max_fps` from `min_instantaneous_reciprocal_fps` / `max_instantaneous_reciprocal_fps`, and implements both `Reciprocal P99/P99.9` and `Slowest 1% / 0.1% Mean` with statistical sufficiency flags (`N >= 100`, `N >= 1000`).

## 2. Reproduction of Real Benchmark (`benchmark_2026-11-15_15-09-42`)
- **Status:** `COMPLETE_VERIFIED` (`3,163` frames, `2048×1280`, `gameVersion: 2.31`).
- **Duration:** `64.241450 s` (CSV) vs `64.233047 s` (summary) → `diff = 0.008403 s` $\le$ `0.020815 s` tolerance.
- **Average FPS:** `49.236124` (CSV `N / total_s`) vs `49.242565` (summary) → `diff = 0.006441` $\le$ `0.025953` tolerance.
- **1% Low FPS:** `34.20 FPS` (Reciprocal P99 `29.24 ms`) | `33.71 FPS` (Slowest 1% Mean).
- **0.1% Low FPS:** `34.08 FPS` (Reciprocal P99.9 `29.34 ms`) | `30.88 FPS` (Slowest 0.1% Mean).
- **Game `minFps`/`maxFps` (`34.34`/`79.94`) vs Raw Reciprocals (`24.18`/`143.68`):** Aggregation method in `summary.json` remains unknown and is kept strictly separate.
