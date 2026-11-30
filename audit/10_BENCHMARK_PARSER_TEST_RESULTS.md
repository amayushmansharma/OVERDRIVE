# 10 — Benchmark Parser Synthetic Correctness Test Results

**Experiment ID:** `A-06` (`audit/tests/test_bench_parser.py` → `audit/evidence/A06_bench_parser_tests.txt`, SHA-256: `110ea617c0598f1b713476dc02cc79abc82e3afb866d1e6b70b67fdb5f820cac`)  
**Exit Status:** `0` (**10/10 synthetic unit tests passed in 0.003s**)

> [!NOTE]
> All inputs in `test_bench_parser.py` are **synthetic unit-test fixtures** used strictly to verify mathematical correctness and error handling; they are never presented as hardware evidence.

| Test Case | Condition Verified | Outcome |
| :--- | :--- | :--- |
| `test_constant_frame_times` | 100 frames @ `20.0 ms` → `avg_fps == 50.0`, `stddev == 0.0`, `1% low == 50.0` | **PASS** |
| `test_variable_frame_times_and_percentiles` | 99 @ `10ms` + 1 @ `100ms` → `avg_fps == 100/1.09` (not mean of `1000/ft`), `stutter_count == 1` | **PASS** |
| `test_empty_file` | Empty CSV raises `BenchmarkParseError` | **PASS** |
| `test_missing_columns` | Missing required headers raises `BenchmarkParseError` | **PASS** |
| `test_invalid_numbers` | Non-numeric string raises `BenchmarkParseError` | **PASS** |
| `test_negative_zero_nan_inf` | `-5.0`, `0.0`, `nan`, `inf`, `-inf` all raise `BenchmarkParseError` | **PASS** |
| `test_truncated_file` | Incomplete CSV row raises `BenchmarkParseError` | **PASS** |
| `test_duplicate_or_out_of_order_index` | Duplicate (`9`) or backward (`5`) index raises `BenchmarkParseError` | **PASS** |
| `test_insufficient_samples` | `< 10` frames raises `BenchmarkParseError` | **PASS** |
| `test_summary_json_errors` | Unsupported `RootType` & missing required fields raise `BenchmarkParseError`; extra unknown fields tolerated | **PASS** |
