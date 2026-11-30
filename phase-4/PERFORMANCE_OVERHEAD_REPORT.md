# Service & Telemetry Overhead Report

**Artifact:** [service_overhead_report.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/service_overhead_report.json)
**Measurement Method:** Standalone release-compiled (`swiftc -O`) probe harness exercising `OverdriveAppServices` (`SessionManager`, `SamplingCoordinator`, `SessionReadinessEngine`, `UniversalGameDiscoveryService`, and WAL-mode `OverdriveRepository`) for 10 consecutive 1 Hz telemetry + readiness + SQLite persistence cycles with `experimental_power_enabled = false`.

## Measured Host Results (`Mac17,2` / Build `25G332`)

| Metric | Measured Value |
| :--- | :--- |
| Cadence / Sample Count | `1000 ms` (`1 Hz`), `10` measured cycles after sample-0 warm-up |
| Wall Elapsed Duration | `10.568 s` |
| Self CPU Time (`getrusage(RUSAGE_SELF)`) | `0.05394 s` (`53.94 ms` user + sys over 10 cycles) |
| **Self CPU Overhead (% of 1 Core)** | **`0.510%`** (`0.051%` of 10-core total capacity) |
| Sampling Duration per Cycle (Median) | `0.295 ms` |
| Sampling Duration per Cycle (Max) | `0.409 ms` |
| Missed 1 Hz Deadlines | `0` |
| Physical Footprint (`od_read_process_metrics`) | `6,210,064` bytes (`5.92 MiB`) start -> `6,357,520` bytes (`6.06 MiB`) end (`+147,456` bytes delta) |
| Resident Size | `21,626,880` bytes start -> `21,839,872` bytes end |

## Engineering Conclusion
Running the full native intelligence stack (`SessionManager` + `SessionReadinessEngine` process contention sweep + SQLite WAL persistence) at 1 Hz consumes roughly half a percent of a single Apple M5 core and ~6.1 MiB physical memory footprint with sub-millisecond collection latency and zero missed 1 Hz deadlines.
