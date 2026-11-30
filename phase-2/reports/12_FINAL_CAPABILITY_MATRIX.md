# 12 — Final Phase 2 Capability Matrix

| Capability | Impl Status | Runtime Verification | Provider | Public/Private | Privileges | Validation Scope | Evidence Ref | Known Limitations | Prod Suitability |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **System CPU utilization** | Implemented | **Verified** | `mach.host_statistics64` | Public | None | `Mac17,2` macOS 26.7.2 | `telemetry_default_sample.jsonl` | 1st sample is `insufficient_samples` | **High** |
| **Per-core CPU utilization** | Implemented | **Verified** | `mach.host_processor_info` | Public | None | `Mac17,2` (10 logical cores) | `OverdriveTelemetryTests` | Logical core index only (no P/E guess) | **High** |
| **Per-process CPU utilization** | Implemented | **Verified** | `libproc.proc_pid_rusage` | Public | None (user PIDs) | Same-user PIDs | `telemetry_default_sample.jsonl` | `EPERM` on root daemons | **High** |
| **Unified memory components** | Implemented | **Verified** | `mach.host_statistics64` | Public | None | Dynamic page size (`16384` B) | `telemetry_default_sample.jsonl` | Component bytes only (no double-count) | **High** |
| **Memory pressure & Swap** | Implemented | **Verified** | `sysctl` | Public | None | `Mac17,2` macOS 26.7.2 | `telemetry_default_sample.jsonl` | Categorical pressure (`normal/warn/critical`) | **High** |
| **Physical memory footprint** | Implemented | **Verified** | `libproc` (`ri_phys_footprint`) | Public | None (user PIDs) | Self + user PIDs | `sustained_overhead_report.json` | User PIDs only | **High** |
| **Thermal state** | Implemented | **Verified** | `ProcessInfo.thermalState` | Public | None | `Mac17,2` | `telemetry_default_sample.jsonl` | Coarse 4-state enum; never °C | **High** |
| **Game detection** | Implemented | **Verified** | `NSWorkspace` + `libproc` | Public | None | Cyberpunk 2077 | `cli_outputs.txt` | Native verified bundles only | **High** |
| **Cyberpunk bench discovery** | Implemented | **Verified** | `FileManager` | Public | User read | Container `benchmarkResults/` | `cli_outputs.txt` | Assumes default container or `--directory` | **High** |
| **Benchmark parsing & completeness** | Implemented | **Verified** | `OverdriveBenchmark` | Game-specific | User read | 3,163-frame Cyberpunk run + 8 tests | `cli_outputs.txt`, `swift_test_release.txt` | Schema `worldBenchmarkSummary` v2.31 | **High** |
| **Benchmark comparison** | Implemented | **Verified** | `BenchmarkComparator` | Game-specific | User read | Unit tested (Categories A–D) | `OverdriveBenchmarkTests` | Descriptive only; no p-values | **High** |
| **Experimental CPU/GPU power** | Implemented (opt-in) | **Verified at idle** | `IOReport` (`dlopen`) | **Private** | None | `Reference-cross-validated at idle` (`Mac17,2`) | `telemetry_experimental_power_sample.jsonl` | Uncalibrated at gaming loads; macOS 27+ spike risk | **Experimental** |
| **Live FPS & live frame times** | **Excluded** | Excluded | N/A | N/A | N/A | A-09 inconclusive | `milestone-0/02_A09` | SIP blocks injection; HUD inconclusive | **Excluded** |
| **CPU/GPU °C, MHz, Fan RPM** | **Excluded** | Excluded | N/A | Private | N/A | Unmapped sensors | `audit/06`, `07` | Cannot map die °C/MHz/RPM safely | **Excluded** |
| **Config writes & auto-opt** | **Excluded** | Excluded | N/A | N/A | N/A | Deferred to Phase 3+ | `milestone-0/08` | Out of Phase 2 scope | **Excluded** |
