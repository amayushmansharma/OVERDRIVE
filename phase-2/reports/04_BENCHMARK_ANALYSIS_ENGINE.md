# 04 — Benchmark Analysis Engine (Milestone 2.4)

**Status:** **Verified (Remediated)**  
**Raw Evidence:** `phase-2/evidence/benchmarks/cyberpunk_bench_parse.json`, `phase-2/evidence/tests/swift_test_release.txt`

## 1. Native Swift Implementation (`OverdriveBenchmark`)
- **`StrictCSVParser.swift`:** Pure Swift RFC-4180 parser (BOM stripping, LF/CRLF, escaped quotes, duplicate raw/normalized header checks, bounded field/row limits).
- **`StrictJSONValidator.swift`:** Pure Swift RFC-8259 parser rejecting duplicate object keys, `NaN`/`Infinity`, booleans in numeric fields, and nesting `> 32`.
- **`FileStabilityChecker.swift`:** Uses `open(O_RDONLY | O_NOFOLLOW)`, `fstat`, bounded `read()`, post-read `fstat`/`lstat` identity verification, and re-checks both `frames.csv` and `summary.json` immediately prior to returning `.completeVerified`. (Sub-tick concurrent writes remain an inherent POSIX lockless limitation.)
- **`BenchmarkStatistics.swift`:** Enforces `0..N-1` index continuity, per-token fixed-decimal precision bounds (explicitly rejecting scientific notation `e`/`E`) plus `0.0001 s` IEEE-754 float accumulation margin, Neumaier compensated summation, linear-interpolated percentiles, distinct `Reciprocal P99/P99.9` and `Slowest 1%/0.1% Mean`, and distinct `game_reported_min/max_fps`.
- **`BenchmarkComparator.swift`:** Evaluates `gameVersion`, `macProductName`, `osVersion`, `renderWidth`, `renderHeight`, `presetName`, `mfxEnabled`, `fsr3FrameGenEnabled`, `drsEnabled`, `fpsClamp`; never treats equal `nil` metadata as `.comparable` (downgrades missing metadata to `.descriptiveOnly`).

## 2. Real Benchmark Reproduction (`benchmark_2026-11-15_15-09-42`)
- **Status:** `complete_verified` (`3,163` frames, `64.241450 s`, Avg FPS `49.236124` vs game-reported `49.242565`, duration diff `0.008403 s` $\le$ `0.015915 s` per-token tolerance, FPS diff `0.006441` $\le$ `0.013198`).
- `OverdriveBenchmarkTests` (`11/11` test groups including real reproduction with explicit `.enabled(if:)` gating and deterministic fuzzing) pass.
