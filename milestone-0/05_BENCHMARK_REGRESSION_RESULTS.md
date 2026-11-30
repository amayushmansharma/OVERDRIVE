# 05 — Benchmark Regression Test Results

**Test Suite:** `milestone-0/tests/test_bench_parser_v2.py`  
**Raw Evidence:** `milestone-0/evidence/benchmark/M0_bench_tests_v2.txt`  
**Result:** **8/8 test groups passed in `0.008s` (`EXIT=0`)**

*(All fixtures in `test_bench_parser_v2.py` are synthetic unit-test fixtures.)*

| Test Group | Failure Modes / Invariants Covered | Outcome |
| :--- | :--- | :--- |
| `test_valid_constant_and_stats` | Constant 20ms FT, total duration, `N/total_s` Avg FPS, variance=0, sufficiency flags | **PASS** |
| `test_valid_variable_and_slowest_means` | Variable FT, `N/total_s` != mean instantaneous FPS, slowest-1%-mean, 2x median stutter | **PASS** |
| `test_frame_index_continuity_failures` | Missing index `2`, wrong start `1`, negative, duplicate, `True`, overflow `10000001` | **PASS** |
| `test_csv_structure_and_encoding_failures` | Empty, header-only, missing col, duplicate raw/normalized header, extra/missing fields, bad quote, UTF-16 bytes | **PASS** |
| `test_invalid_frame_times` | `0`, `-5.0`, `nan`, `inf`, `-inf`, empty, `"abc"`, `"True"`, `1e309` overflow | **PASS** |
| `test_invalid_json_summaries` | Non-object root, bad `RootType`, non-object `Data`, missing keys, `bool` as `averageFps`/`frameNumber`, float `frameNumber`, negative/zero `time`, `NaN`/`Infinity`, duplicate JSON keys, `avg > max` | **PASS** |
| `test_completeness_and_cross_validation` | `STANDALONE_UNVERIFIED` without summary, `COMPLETE_VERIFIED` match, frame-count mismatch, duration mismatch | **PASS** |
| `test_missing_file` | Missing file raises `BenchmarkParseError` | **PASS** |
